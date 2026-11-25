"""Reproducible generation artifacts. Importable without inference dependencies.

Judges consume generations.jsonl only after generate_run returns (and closes its
backend). The v1 prompt-suite contract remains fixed-history/final-turn by default.
"""
from contextlib import nullcontext
from dataclasses import asdict, dataclass
import copy
import gc
import hashlib
import importlib.metadata
import json
import math
import platform
from pathlib import Path
import re
import subprocess
import time

from elyrii_ai.training.prompt_suite import generation_messages, validate_messages


def digest(data):
    return hashlib.sha256(data).hexdigest()


def file_hash(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()


def tree_hash(path):
    files = {str(p.relative_to(path)): file_hash(p)
             for p in sorted(Path(path).rglob('*')) if p.is_file()}
    if not files:
        raise ValueError(f'No files in {path}')
    return {'sha256': digest(json.dumps(files, sort_keys=True).encode()), 'files': files}


@dataclass(frozen=True)
class GenerationSettings:
    mode: str = 'base'
    revision: str | None = None
    max_new_tokens: int = 256
    seed: int = 42
    sample: bool = False
    temperature: float = 0.7
    top_p: float = 0.9
    robustness_seeds: tuple = ()
    history: str = 'fixed'
    device: str = 'cuda'
    dtype: str = 'float16'
    quantization: str = 'nf4'

    def validate(self, model_path, adapter_path):
        if self.mode not in {'base', 'adapter', 'paired'}:
            raise ValueError('Unknown generation mode')
        if self.history not in {'fixed', 'generated'}:
            raise ValueError('History must be fixed or generated')
        if self.device not in {'cpu', 'cuda'} or self.dtype not in {'float32', 'float16', 'bfloat16'}:
            raise ValueError('Unsupported device/dtype')
        if self.quantization not in {'none', 'nf4'}:
            raise ValueError('Unsupported quantization')
        if self.device == 'cpu' and (self.quantization != 'none' or self.dtype == 'float16'):
            raise ValueError('CPU requires --quantization none and float32 or bfloat16')
        if self.max_new_tokens <= 0 or not math.isfinite(self.temperature) or self.temperature <= 0 or not 0 < self.top_p <= 1:
            raise ValueError('Invalid generation limits/temperature/top_p')
        seeds = (self.seed, *self.robustness_seeds)
        if any(not isinstance(s, int) or not 0 <= s < 2**32 for s in seeds):
            raise ValueError('Seeds must be integers in [0, 2**32)')
        if len(set(self.robustness_seeds)) != len(self.robustness_seeds) or len(self.robustness_seeds) > 10:
            raise ValueError('Use at most ten distinct robustness seeds')
        if self.mode == 'paired' and self.sample:
            raise ValueError('Paired primary comparison is greedy; use --robustness_seeds for sampling')
        if not Path(model_path).is_dir() and not re.fullmatch(r'[0-9a-f]{40}', self.revision or ''):
            raise ValueError('Remote models require --revision with a full immutable commit SHA')
        if self.mode == 'base' and adapter_path:
            raise ValueError('Base-only mode cannot take an adapter')
        if self.mode != 'base':
            if not adapter_path:
                raise ValueError('Adapter/paired mode requires --adapter_path')
            path = Path(adapter_path)
            config = json.loads((path / 'adapter_config.json').read_text())
            if config.get('base_model_name_or_path') != model_path:
                raise ValueError('Adapter base_model_name_or_path does not match --model_path')
            if config.get('revision') and config['revision'] != self.revision:
                raise ValueError('Adapter revision does not match --revision')
            if config.get('peft_type') != 'LORA' or config.get('task_type') != 'CAUSAL_LM':
                raise ValueError('Only causal-LM LoRA adapters are supported')
            if config.get('bias', 'none') != 'none' or config.get('lora_bias') or config.get('modules_to_save') or config.get('layer_replication') or config.get('alora_invocation_tokens') or config.get('trainable_token_indices'):
                raise ValueError('Adapter modifies shared base state or requires unsupported activation')
            if not (path / 'adapter_model.safetensors').is_file():
                raise ValueError('Missing adapter_model.safetensors')

    def parameters(self, sample=None):
        sample = self.sample if sample is None else sample
        params = {'max_new_tokens': self.max_new_tokens, 'do_sample': sample,
                  'num_beams': 1, 'use_cache': True}
        if sample:
            params.update(temperature=self.temperature, top_p=self.top_p, top_k=0)
        return params


class TransformersBackend:
    def __init__(self, model_path, adapter_path, settings):
        import torch
        from huggingface_hub import snapshot_download
        from transformers import AutoConfig, AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig
        from peft import PeftModel

        self.torch = torch
        self.model = None
        self.tokenizer = None
        self.settings = settings
        if settings.device == 'cuda' and not torch.cuda.is_available():
            raise ValueError('CUDA requested but unavailable')
        kwargs = {'revision': settings.revision}
        config = AutoConfig.from_pretrained(model_path, **kwargs)
        self.limit = getattr(config, 'max_position_embeddings', None)
        if not isinstance(self.limit, int) or self.limit <= 0:
            raise ValueError('Model must declare a finite max_position_embeddings')
        tokenizer_source = model_path
        if not Path(model_path).is_dir():
            # Resolve an immutable local snapshot; also avoids Transformers'
            # offline tokenizer path handling mistaking an HF ID for a directory.
            tokenizer_source = snapshot_download(
                model_path, revision=settings.revision,
                allow_patterns=['config.json', 'tokenizer*', 'special_tokens_map.json',
                                'chat_template*', 'additional_chat_templates/*'])
        self.tokenizer = AutoTokenizer.from_pretrained(tokenizer_source, use_fast=False)
        if not self.tokenizer.chat_template:
            raise ValueError('Tokenizer has no chat template')
        if self.tokenizer.pad_token_id is None:
            self.tokenizer.pad_token = self.tokenizer.eos_token
        if self.tokenizer.eos_token_id is None:
            raise ValueError('Tokenizer requires an EOS token')
        dtype = getattr(torch, settings.dtype)
        quant = None
        if settings.quantization == 'nf4':
            quant = BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type='nf4',
                                      bnb_4bit_compute_dtype=dtype, bnb_4bit_use_double_quant=True)
        try:
            self.model = AutoModelForCausalLM.from_pretrained(
                model_path, **kwargs, dtype=dtype, quantization_config=quant,
                device_map={'': settings.device})
            if settings.mode != 'base':
                self.model = PeftModel.from_pretrained(self.model, adapter_path, is_trainable=False)
                self.model.set_adapter('default')
            self.model.eval()
            self.metadata = {
                'base_revision': getattr(config, '_commit_hash', None) or settings.revision,
                'tokenizer_revision': self.tokenizer.init_kwargs.get('_commit_hash') or settings.revision,
                'chat_template': self.tokenizer.chat_template,
                'chat_template_sha256': digest(self.tokenizer.chat_template.encode()),
                'tokenizer_files_sha256': {p.name: file_hash(p) for p in Path(tokenizer_source).iterdir()
                                           if p.is_file() and (p.name.startswith('tokenizer') or p.name == 'special_tokens_map.json')},
                'device': str(self.model.device), 'dtype': str(dtype),
                'parameter_dtypes': sorted({str(p.dtype) for p in self.model.parameters()}),
                'quantization': quant.to_dict() if quant else None, 'context_limit': self.limit,
                'cuda_version': torch.version.cuda,
                'device_name': torch.cuda.get_device_name() if settings.device == 'cuda' else 'cpu',
                'deterministic_algorithms': torch.are_deterministic_algorithms_enabled(),
            }
        except Exception:
            self.close()
            raise

    def activation(self, mode):
        if self.settings.mode == 'base':
            if mode != 'base':
                raise RuntimeError('Adapter requested on bare base')
            return nullcontext()
        return self.model.disable_adapter() if mode == 'base' else nullcontext()

    def verify_activation(self, mode):
        if self.settings.mode == 'base':
            if getattr(self.model, 'peft_config', None):
                raise RuntimeError('Unexpected adapter on base model')
            return 'bare_base'
        status = self.model.get_model_status()
        if status.num_adapter_layers == 0 or status.enabled != (mode == 'adapter') or status.merged_adapters:
            raise RuntimeError(f'Adapter isolation failed: {status}')
        if mode == 'adapter' and status.active_adapters != ['default']:
            raise RuntimeError('Wrong active adapter')
        return 'enabled:default' if mode == 'adapter' else 'disabled:default'

    def generate(self, messages, mode, seed, parameters):
        from transformers import GenerationConfig, set_seed
        torch = self.torch
        inputs = self.tokenizer.apply_chat_template(
            messages, add_generation_prompt=True, return_tensors='pt', return_dict=True,
            truncation=False)
        inputs = {k: v.to(self.model.device) for k, v in inputs.items()}
        count = inputs['input_ids'].shape[-1]
        common = {'input_tokens': count, 'input_token_ids': inputs['input_ids'][0].tolist(),
                  'serialized_prompt': self.tokenizer.apply_chat_template(
                      messages, add_generation_prompt=True, tokenize=False),
                  'input_truncated': False}
        if count + parameters['max_new_tokens'] > self.limit:
            return {**common, 'response': '', 'output_tokens': 0, 'output_token_ids': [],
                    'finish_reason': 'input_too_long', 'output_truncated': False,
                    'error': f'{count} input + {parameters["max_new_tokens"]} output exceeds {self.limit}',
                    'latency_seconds': 0.0, 'empty_response': True}
        # Fresh config avoids hidden sampling/penalty settings from model repositories.
        config = GenerationConfig(**parameters, eos_token_id=self.tokenizer.eos_token_id,
                                  pad_token_id=self.tokenizer.pad_token_id,
                                  bos_token_id=self.tokenizer.bos_token_id)
        set_seed(seed)
        with self.activation(mode), torch.inference_mode():
            activation = self.verify_activation(mode)
            if self.settings.device == 'cuda':
                torch.cuda.synchronize()
            start = time.perf_counter()
            output = self.model.generate(**inputs, generation_config=config)
            if self.settings.device == 'cuda':
                torch.cuda.synchronize()
            elapsed = time.perf_counter() - start
        tokens = output[0, count:].tolist()
        response = self.tokenizer.decode(tokens, skip_special_tokens=True).strip()
        eos = bool(tokens) and tokens[-1] == self.tokenizer.eos_token_id
        return {**common, 'response': response, 'output_tokens': len(tokens),
                'output_token_ids': tokens, 'finish_reason': 'eos' if eos else 'length',
                'output_truncated': not eos, 'empty_response': not bool(response),
                'error': None, 'latency_seconds': elapsed, 'adapter_activation': activation,
                'effective_generation_config': config.to_dict()}

    def close(self):
        self.model = None
        self.tokenizer = None
        gc.collect()
        if self.torch.cuda.is_available():
            self.torch.cuda.empty_cache()


def code_state():
    root = Path(__file__).resolve().parents[2]
    def git(*args):
        return subprocess.check_output(['git', '-C', str(root), *args], text=True).strip()
    try:
        status = git('status', '--porcelain')
        return {'revision': git('rev-parse', 'HEAD'), 'dirty': bool(status), 'status': status}
    except (OSError, subprocess.CalledProcessError):
        return {'revision': None, 'dirty': None, 'status': 'unavailable'}


def generate_run(cases, model_path, adapter_path, settings, system_prompt,
                 prompts_file, output_dir, backend_factory=TransformersBackend):
    """Write durable records, close GPU ownership, then return records for judging.

    Each generated-history trajectory starts afresh for each mode and seed;
    fixture assistant messages are replaced only in that explicit opt-in mode.
    """
    settings.validate(model_path, adapter_path)
    if not cases:
        raise ValueError('No cases selected')
    for case in cases:
        validate_messages(case['messages'])
    if len({c['id'] for c in cases}) != len(cases):
        raise ValueError('Duplicate selected case IDs')
    output_dir = Path(output_dir)
    # Refuse overwriting an earlier generation run, including failed runs.
    output_dir.mkdir(parents=True, exist_ok=False)
    packages = {}
    for name in ('torch', 'transformers', 'peft', 'accelerate', 'bitsandbytes', 'tokenizers', 'safetensors', 'numpy', 'huggingface-hub', 'sentencepiece'):
        try:
            packages[name] = importlib.metadata.version(name)
        except importlib.metadata.PackageNotFoundError:
            packages[name] = None
    manifest = {
        'schema_version': 1, 'status': 'initializing', 'settings': asdict(settings),
        'model': model_path, 'adapter_path': adapter_path, 'adapter': tree_hash(adapter_path) if adapter_path else None,
        'local_base': tree_hash(model_path) if Path(model_path).is_dir() else None,
        'code': code_state(), 'packages': packages, 'python': platform.python_version(),
        'implementation_sha256': {p.name: file_hash(p) for p in (Path(__file__), Path(__file__).with_name('evaluate.py'), Path(__file__).with_name('prompt_suite.py'))},
        'system_prompt': system_prompt, 'system_prompt_sha256': digest(system_prompt.encode()),
        'prompt_suite_file': str(Path(prompts_file).resolve()),
        'prompt_suite_sha256': file_hash(prompts_file), 'selected_cases': copy.deepcopy(cases),
        'selected_splits': sorted({c.get('split', 'legacy') for c in cases}),
        'primary_generation_parameters': settings.parameters(),
        'robustness_generation_parameters': settings.parameters(True) if settings.robustness_seeds else None,
        'reproducibility': 'Seeds and greedy decoding do not guarantee identical outputs across devices, kernels or package versions. Compare saved token IDs on repeated runs.',
    }
    manifest_path = output_dir / 'manifest.json'
    def save_manifest():
        manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n')
    save_manifest()
    backend = None
    records = []
    try:
        backend = backend_factory(model_path, adapter_path, settings)
        manifest['runtime'] = backend.metadata
        manifest['status'] = 'generating'
        save_manifest()
        modes = ('base', 'adapter') if settings.mode == 'paired' else (settings.mode,)
        trials = [('primary', settings.seed, settings.parameters())]
        trials += [('robustness', seed, settings.parameters(True)) for seed in settings.robustness_seeds]
        with (output_dir / 'generations.jsonl').open('x', encoding='utf-8') as stream:
            for case in cases:
                for trial, seed, parameters in trials:
                    for mode in modes:
                        history = []
                        turns = [len(case['messages']) - 1] if settings.history == 'fixed' else range(0, len(case['messages']), 2)
                        for turn in turns:
                            if settings.history == 'fixed':
                                history = copy.deepcopy(case['messages'])
                            else:
                                history.append(copy.deepcopy(case['messages'][turn]))
                            messages = generation_messages({'messages': history}, system_prompt)
                            start = time.perf_counter()
                            try:
                                result = backend.generate(messages, mode, seed, parameters)
                            except Exception as exc:
                                result = {'response': '', 'input_tokens': None, 'output_tokens': None,
                                          'finish_reason': 'error', 'input_truncated': False,
                                          'output_truncated': False, 'empty_response': True,
                                          'error': f'{type(exc).__name__}: {exc}',
                                          'latency_seconds': time.perf_counter() - start}
                            row = {'schema_version': 1, 'case_id': case['id'], 'mode': mode,
                                   'trial': trial, 'seed': seed, 'history': settings.history,
                                   'turn_index': turn, 'is_final_turn': turn == len(case['messages']) - 1,
                                   'messages': messages, 'generation_parameters': parameters, **result}
                            stream.write(json.dumps(row, ensure_ascii=False) + '\n')
                            stream.flush()
                            records.append(row)
                            if result['error'] or result['empty_response']:
                                break
                            history.append({'role': 'assistant', 'content': result['response']})
        manifest['status'] = 'complete_with_errors' if any(r['error'] for r in records) else 'complete'
        manifest['record_count'] = len(records)
        manifest['generations_sha256'] = file_hash(output_dir / 'generations.jsonl')
    except BaseException as exc:
        manifest['status'] = 'failed'
        manifest['error'] = f'{type(exc).__name__}: {exc}'
        raise
    finally:
        if backend is not None:
            backend.close()
        save_manifest()
    return records
