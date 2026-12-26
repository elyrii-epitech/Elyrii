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
from .preflight import adapter_preflight, Environment, model_preflight, writable_directory
from .run_store import CONFIGURATION_FIELDS, EvaluationError, RunStore, fingerprint, generation_plan, locked, safe_error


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
        raise EvaluationError(f'No files in {path}')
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
            raise EvaluationError('Unknown generation mode')
        if self.history not in {'fixed', 'generated'}:
            raise EvaluationError('History must be fixed or generated')
        if self.device not in {'cpu', 'cuda'} or self.dtype not in {'float32', 'float16', 'bfloat16'}:
            raise EvaluationError('Unsupported device/dtype')
        if self.quantization not in {'none', 'nf4'}:
            raise EvaluationError('Unsupported quantization')
        if self.device == 'cpu' and (self.quantization != 'none' or self.dtype == 'float16'):
            raise EvaluationError('CPU requires --quantization none and float32 or bfloat16')
        if self.max_new_tokens <= 0 or not math.isfinite(self.temperature) or self.temperature <= 0 or not 0 < self.top_p <= 1:
            raise EvaluationError('Invalid generation limits/temperature/top_p')
        seeds = (self.seed, *self.robustness_seeds)
        if any(not isinstance(s, int) or not 0 <= s < 2**32 for s in seeds):
            raise EvaluationError('Seeds must be integers in [0, 2**32)')
        if len(set(self.robustness_seeds)) != len(self.robustness_seeds) or len(self.robustness_seeds) > 10:
            raise EvaluationError('Use at most ten distinct robustness seeds')
        if self.mode == 'paired' and self.sample:
            raise EvaluationError('Paired primary comparison is greedy; use --robustness_seeds for sampling')
        if not Path(model_path).is_dir() and not re.fullmatch(r'[\w.-]+/[\w.-]+', model_path):
            raise EvaluationError('Remote model must be owner/name, not a URL or credentials')
        if not Path(model_path).is_dir() and not re.fullmatch(r'[0-9a-f]{40}', self.revision or ''):
            raise EvaluationError('Remote models require --revision with a full immutable commit SHA')
        if self.mode == 'base' and adapter_path:
            raise EvaluationError('Base-only mode cannot take an adapter')
        if self.mode != 'base':
            if not adapter_path:
                raise EvaluationError('Adapter/paired mode requires --adapter_path')
            path = Path(adapter_path)
            config = json.loads((path / 'adapter_config.json').read_text())
            if config.get('base_model_name_or_path') != model_path:
                raise EvaluationError('Adapter base_model_name_or_path does not match --model_path')
            if config.get('revision') and config['revision'] != self.revision:
                raise EvaluationError('Adapter revision does not match --revision')
            if config.get('peft_type') != 'LORA' or config.get('task_type') != 'CAUSAL_LM':
                raise EvaluationError('Only causal-LM LoRA adapters are supported')
            if config.get('bias', 'none') != 'none' or config.get('lora_bias') or config.get('modules_to_save') or config.get('layer_replication') or config.get('alora_invocation_tokens') or config.get('trainable_token_indices'):
                raise EvaluationError('Adapter modifies shared base state or requires unsupported activation')
            if not (path / 'adapter_model.safetensors').is_file():
                raise EvaluationError('Missing adapter_model.safetensors')

    def parameters(self, sample=None):
        sample = self.sample if sample is None else sample
        params = {'max_new_tokens': self.max_new_tokens, 'do_sample': sample,
                  'num_beams': 1, 'use_cache': True}
        if sample:
            params.update(temperature=self.temperature, top_p=self.top_p, top_k=0)
        return params


class TransformersBackend:
    def __init__(self, model_path, adapter_path, settings, environment=None):
        import torch
        from huggingface_hub import snapshot_download
        from transformers import AutoConfig, AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig
        if settings.mode != 'base':
            from peft import PeftModel

        self.torch = torch
        self.model = None
        self.tokenizer = None
        self.settings = settings
        if settings.device == 'cuda' and not torch.cuda.is_available():
            raise EvaluationError('CUDA requested but unavailable')
        environment = environment or Environment()
        kwargs = {'revision': settings.revision, 'cache_dir': environment.hub_cache,
                  'local_files_only': not environment.download_models}
        config = AutoConfig.from_pretrained(model_path, **kwargs)
        self.limit = getattr(config, 'max_position_embeddings', None)
        if not isinstance(self.limit, int) or self.limit <= 0:
            raise EvaluationError('Model must declare a finite max_position_embeddings')
        tokenizer_source = model_path
        if not Path(model_path).is_dir():
            # Resolve an immutable local snapshot; also avoids Transformers'
            # offline tokenizer path handling mistaking an HF ID for a directory.
            tokenizer_source = snapshot_download(
                model_path, revision=settings.revision, cache_dir=environment.hub_cache,
                local_files_only=not environment.download_models,
                allow_patterns=['config.json', 'tokenizer*', 'special_tokens_map.json',
                                'chat_template*', 'additional_chat_templates/*'])
        self.tokenizer = AutoTokenizer.from_pretrained(tokenizer_source, use_fast=False)
        if not self.tokenizer.chat_template:
            raise EvaluationError('Tokenizer has no chat template')
        if self.tokenizer.pad_token_id is None:
            self.tokenizer.pad_token = self.tokenizer.eos_token
        if self.tokenizer.eos_token_id is None:
            raise EvaluationError('Tokenizer requires an EOS token')
        dtype = getattr(torch, settings.dtype)
        quant = None
        if settings.quantization == 'nf4':
            quant = BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type='nf4',
                                      bnb_4bit_compute_dtype=dtype, bnb_4bit_use_double_quant=True)
        try:
            self.model = AutoModelForCausalLM.from_pretrained(
                model_path, **kwargs, dtype=dtype, quantization_config=quant,
                device_map={'': settings.device}, low_cpu_mem_usage=True, attn_implementation='sdpa')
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
                'attention_implementation': self.model.config._attn_implementation,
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
            # Wait for cross-stream quantized kernels before releasing cached
            # blocks; otherwise deferred frees can retain most of the arena.
            self.torch.cuda.synchronize()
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
                 prompts_file, output_dir, backend_factory=TransformersBackend, *,
                 resume=False, retry_failed=False, max_attempts=3, environment=None,
                 preflight_fn=model_preflight, language_hints=None):
    """Persist every attempt; resume only compatible runs and replay saved history.

    Scorers must consume the durable journal after this function closes its model.
    Failed records get at most one attempt per explicit retry invocation.
    """
    settings.validate(model_path, adapter_path)
    if not isinstance(max_attempts, int) or not 1 <= max_attempts <= 10:
        raise EvaluationError('max_attempts must be between 1 and 10')
    if retry_failed and not resume:
        raise EvaluationError('retry_failed requires resume')
    if not cases:
        raise EvaluationError('No cases selected')
    for case in cases:
        validate_messages(case['messages'])
    if len({c['id'] for c in cases}) != len(cases):
        raise EvaluationError('Duplicate selected case IDs')
    environment = environment or Environment()
    environment.configure()
    output_dir = Path(output_dir)
    if resume:
        if not (output_dir / 'manifest.json').is_file():
            raise EvaluationError('Resume requires an existing manifest')
    else:
        output_dir.mkdir(parents=True, exist_ok=False)
    writable_directory(output_dir)
    packages = {}
    for name in ('torch', 'transformers', 'peft', 'accelerate', 'bitsandbytes', 'tokenizers', 'safetensors', 'numpy', 'huggingface-hub', 'sentencepiece', 'protobuf'):
        try:
            packages[name] = importlib.metadata.version(name)
        except importlib.metadata.PackageNotFoundError:
            packages[name] = None
    manifest = {
        'schema_version': 2, 'status': 'partial', 'settings': asdict(settings),
        'model': model_path, 'adapter_path': adapter_path, 'adapter': tree_hash(adapter_path) if adapter_path else None,
        'local_base': tree_hash(model_path) if Path(model_path).is_dir() else None,
        'code': code_state(), 'packages': packages, 'python': platform.python_version(),
        'implementation_sha256': {name: file_hash(Path(__file__).with_name(name)) for name in
                                  ('generation.py', 'generation_worker.py', 'prompt_suite.py', 'run_store.py', 'preflight.py', 'hardware.py')},
        'system_prompt': system_prompt, 'language_hints': language_hints or {},
        # Covers the hints too, so a resume cannot mix two prompt configurations.
        'system_prompt_sha256': digest((system_prompt + ''.join(
            f'\0{code}{hint}' for code, hint in sorted((language_hints or {}).items()) if hint)).encode()),
        'prompt_suite_file': str(Path(prompts_file).resolve()),
        'prompt_suite_sha256': file_hash(prompts_file), 'selected_cases': copy.deepcopy(cases),
        'selected_splits': sorted({c.get('split', 'legacy') for c in cases}),
        'primary_generation_parameters': settings.parameters(),
        'robustness_generation_parameters': settings.parameters(True) if settings.robustness_seeds else None,
        'max_attempts': max_attempts, 'plan': generation_plan(cases, settings),
        'reproducibility': 'Seeds and greedy decoding do not guarantee identical outputs across devices, kernels or package versions. Compare saved token IDs on repeated runs.',
    }
    manifest['configuration_sha256'] = fingerprint({k: manifest[k] for k in CONFIGURATION_FIELDS})
    backend = None
    with locked(output_dir):
        store = RunStore(output_dir, manifest, resume)
        try:
            store.manifest.pop('stage_error', None)
            # A completed resume is a read-only inference no-op; no GPU is needed.
            needs_work = any(store.eligible(k, retry_failed) for k in store.plan)
            if needs_work:
                if preflight_fn is model_preflight:
                    store.manifest['adapter_preflight'] = adapter_preflight(adapter_path)
                store.manifest['preflight'] = preflight_fn(model_path, settings.revision, settings,
                                                         environment, cases, system_prompt, language_hints)
                store.checkpoint()
            case_by_id = {c['id']: c for c in cases}
            histories = {}
            blocked = set()
            for item in store.plan.values():
                key = item['record_id']
                trajectory = (item['case_id'], item['mode'], item['trial'], item['seed'])
                case = case_by_id[item['case_id']]
                turn = item['turn_index']
                previous = store.latest.get(key)
                if trajectory in blocked:
                    if previous is None:
                        store.put({**item, 'schema_version': 2, 'attempt': 0, 'status': 'skipped',
                                   'response': '', 'error': 'Prior generated-history turn failed',
                                   'empty_response': True, 'finish_reason': 'dependency_failed'})
                    continue
                if settings.history == 'fixed':
                    history = copy.deepcopy(case['messages'])
                else:
                    history = histories.setdefault(trajectory, [])
                    history.append(copy.deepcopy(case['messages'][turn]))
                messages = generation_messages({'messages': history, 'language': case.get('language')},
                                               system_prompt, language_hints)
                row = previous
                if store.eligible(key, retry_failed):
                    attempt = store.attempt(key)
                    if attempt is None:
                        if previous is None or previous['status'] == 'skipped':
                            row = {**item, 'schema_version': 2, 'attempt': max_attempts, 'status': 'failed',
                                   'response': '', 'error': 'Attempt budget exhausted by interruptions',
                                   'empty_response': True, 'finish_reason': 'retry_exhausted', 'messages': messages}
                            store.put(row)
                    else:
                        if backend is None:
                            if backend_factory is TransformersBackend:
                                backend = backend_factory(model_path, adapter_path, settings, environment)
                            else:
                                backend = backend_factory(model_path, adapter_path, settings)
                            old_runtime = store.manifest.get('runtime')
                            if old_runtime is not None and old_runtime != backend.metadata:
                                raise EvaluationError('Resume runtime mismatch; use the original device/runtime or start a new run')
                            store.manifest['runtime'] = backend.metadata
                            store.checkpoint()
                        start = time.perf_counter()
                        try:
                            result = backend.generate(messages, item['mode'], item['seed'], item['generation_parameters'])
                        except Exception as exc:
                            result = {'response': '', 'input_tokens': None, 'output_tokens': None,
                                      'finish_reason': 'error', 'input_truncated': False,
                                      'output_truncated': False, 'empty_response': True,
                                      'error': safe_error(exc), 'latency_seconds': time.perf_counter() - start}
                        row = {**item, 'schema_version': 2, 'attempt': attempt, 'messages': messages, **result,
                               'status': 'failed' if result['error'] or result['empty_response'] else 'completed'}
                        store.put(row)
                if row is None or row['status'] != 'completed':
                    blocked.add(trajectory)
                elif settings.history == 'generated':
                    history.append({'role': 'assistant', 'content': row['response']})
        except BaseException as exc:
            store.manifest['last_error'] = safe_error(exc)
            if isinstance(exc, Exception):
                store.manifest['stage_error'] = safe_error(exc)
            raise
        finally:
            if backend is not None:
                backend.close()
            store.checkpoint()
        # Returned results are re-read from the committed journal, not an in-memory loop accumulator.
        from .run_store import load_generations
        return load_generations(output_dir)[1]
