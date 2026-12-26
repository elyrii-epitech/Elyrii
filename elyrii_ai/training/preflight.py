"""Offline-first evaluation preflight. No model weights are loaded onto a device."""
from dataclasses import dataclass, replace
import importlib.metadata
import json
import math
import os
from pathlib import Path
import re
import struct
import tempfile
import uuid

from .run_store import EvaluationError, safe_error
from .hardware import native_bf16_supported, resolve_dtype


@dataclass(frozen=True)
class Environment:
    cache_dir: str | None = None
    temp_dir: str | None = None
    download_models: bool = False
    min_free_gpu_gib: float = 0.0

    def configure(self):
        if not math.isfinite(self.min_free_gpu_gib) or self.min_free_gpu_gib < 0:
            raise EvaluationError('GPU memory budget must be finite and nonnegative')
        for value in (self.cache_dir, self.temp_dir):
            if value:
                writable_directory(Path(value))
        if self.cache_dir:
            os.environ['HF_HOME'] = str(Path(self.cache_dir).resolve())
        if self.temp_dir:
            os.environ['TMPDIR'] = str(Path(self.temp_dir).resolve())
            tempfile.tempdir = os.environ['TMPDIR']
        # Must be set before importing huggingface_hub/transformers.
        os.environ['HF_HUB_OFFLINE'] = '0' if self.download_models else '1'
        os.environ['HF_HUB_DISABLE_PROGRESS_BARS'] = '1'

    @property
    def hub_cache(self):
        return str(Path(self.cache_dir) / 'hub') if self.cache_dir else None


def writable_directory(path):
    path.mkdir(parents=True, exist_ok=True)
    probe = path / ('.write-check-' + uuid.uuid4().hex)
    try:
        with probe.open('xb') as stream:
            stream.write(b'preflight')
            stream.flush()
            os.fsync(stream.fileno())
    finally:
        probe.unlink(missing_ok=True)


def dependencies(quantization, adapter=True):
    names = ['torch', 'transformers', 'accelerate', 'sentencepiece', 'protobuf', 'safetensors', 'huggingface-hub', 'jsonschema']
    if adapter:
        names.append('peft')
    if quantization == 'nf4':
        names.append('bitsandbytes')
    versions = {}
    for name in names:
        try:
            versions[name] = importlib.metadata.version(name)
        except importlib.metadata.PackageNotFoundError:
            raise EvaluationError(f'Missing {name}; install requirements-evaluation.txt') from None
    return versions


def cached_model(model, revision, environment):
    if Path(model).is_dir():
        return Path(model).resolve()
    if not re.fullmatch(r'[\w.-]+/[\w.-]+', model) or not re.fullmatch(r'[a-f0-9]{40}', revision or ''):
        raise EvaluationError('Remote models require owner/name and a full immutable revision SHA')
    from huggingface_hub import snapshot_download
    try:
        return Path(snapshot_download(
            model, revision=revision, cache_dir=environment.hub_cache,
            local_files_only=not environment.download_models,
            allow_patterns=['config.json', 'generation_config.json', 'tokenizer*',
                            'special_tokens_map.json', 'added_tokens.json', 'vocab.json', 'merges.txt', 'chat_template*',
                            'additional_chat_templates/*', 'model*.safetensors',
                            'model.safetensors.index.json']))
    except Exception:
        raise EvaluationError('Model snapshot unavailable: check access and run --preflight_only --download_models once, then use the same cache offline') from None


def parameter_count(source):
    index = source / 'model.safetensors.index.json'
    files = sorted(set(json.loads(index.read_text())['weight_map'].values())) if index.exists() else ['model.safetensors']
    count = 0
    for name in files:
        path = source / name
        if path.resolve().parent != source.resolve() and not path.is_symlink():
            raise EvaluationError('Unsafe model shard path')
        if not path.is_file():
            raise EvaluationError('Incomplete model cache: missing safetensors shard; repeat explicit setup download')
        count += safetensors_parameters(path)
    return count


def safetensors_parameters(path):
    with path.open('rb') as stream:
        size_bytes = stream.read(8)
        if len(size_bytes) != 8:
            raise EvaluationError('Invalid safetensors header')
        size = struct.unpack('<Q', size_bytes)[0]
        if size > 100_000_000:
            raise EvaluationError('Invalid safetensors header size')
        header = json.loads(stream.read(size))
    count = 0
    for key, tensor in header.items():
        if key != '__metadata__':
            if tensor['data_offsets'][1] + size + 8 > path.stat().st_size:
                raise EvaluationError('Truncated model weight file')
            count += math.prod(tensor['shape'])
    if not count:
        raise EvaluationError('Safetensors file contains no parameters')
    return count


def adapter_preflight(path):
    if path is None:
        return {'status': 'skipped'}
    from peft import PeftConfig
    PeftConfig.from_pretrained(path, local_files_only=True)
    return {'status': 'completed', 'parameters': safetensors_parameters(Path(path) / 'adapter_model.safetensors')}


def memory_check(config, params, settings, context_tokens, minimum):
    import torch
    dtype_bytes = 4 if settings.dtype == 'float32' else 2
    heads = config.get('num_attention_heads', 1)
    kv_heads = config.get('num_key_value_heads', heads)
    head_dim = config.get('head_dim', config.get('hidden_size', 0) // heads)
    kv_bytes = 2 * config.get('num_hidden_layers', 0) * kv_heads * head_dim * context_tokens * dtype_bytes
    # Conservative screening estimate, not a guarantee against runtime OOM.
    weight_bytes = params * (0.65 if settings.quantization == 'nf4' else dtype_bytes)
    estimated_gib = (weight_bytes + kv_bytes) / 2**30 + 2.0
    result = {'estimated_required_gib': estimated_gib, 'minimum_free_gib': minimum,
              'estimate_note': 'Batch 1 weights + KV cache + 2 GiB overhead; runtime OOM remains possible'}
    if settings.device == 'cuda':
        if not torch.cuda.is_available():
            raise EvaluationError('CUDA is not visible to this process; check host/sandbox access')
        if settings.dtype == 'bfloat16' and not native_bf16_supported(torch):
            raise EvaluationError('Native bfloat16 is unavailable; use float16 on Turing GPUs')
        probe = torch.ones(16, device='cuda')
        probe.sum().item()
        del probe
        torch.cuda.empty_cache()
        if settings.quantization == 'nf4':
            try:
                import bitsandbytes as bnb
                probe = torch.ones(64, dtype=getattr(torch, settings.dtype), device='cuda')
                quantized, state = bnb.functional.quantize_4bit(probe, quant_type='nf4')
                torch.cuda.synchronize()
                del probe, quantized, state
            except Exception:
                raise EvaluationError('bitsandbytes NF4 kernel preflight failed; check the pinned CUDA environment') from None
        free, total = torch.cuda.mem_get_info()
        result.update(free_gib=free / 2**30, total_gib=total / 2**30,
                      device_name=torch.cuda.get_device_name(), cuda_version=torch.version.cuda,
                      compute_capability=list(torch.cuda.get_device_capability()))
        if free / 2**30 < max(estimated_gib, minimum):
            raise EvaluationError('Insufficient free CUDA memory for the estimated budget; free memory or change configuration in a new run')
    return result


def model_preflight(model, revision, settings, environment, cases=None, system_prompt='', language_hints=None, context_tokens=2048):
    from .prompt_suite import generation_messages
    if settings.dtype == 'auto':
        settings = replace(settings, dtype=resolve_dtype('auto', settings.device))
    if settings.device == 'cpu' and (settings.quantization != 'none' or settings.dtype == 'float16'):
        raise EvaluationError('CPU runtime requires unquantized float32 or bfloat16')
    versions = dependencies(settings.quantization, settings.mode != 'base')
    source = cached_model(model, revision, environment)
    config = json.loads((source / 'config.json').read_text())
    if config.get('quantization_config'):
        raise EvaluationError('Prequantized base snapshots are unsupported; use dense safetensors with explicit runtime quantization')
    limit = config.get('max_position_embeddings')
    if not isinstance(limit, int) or limit <= 0:
        raise EvaluationError('Model must declare max_position_embeddings')
    params = parameter_count(source)
    from transformers import AutoConfig, AutoTokenizer
    AutoConfig.from_pretrained(source, local_files_only=True)
    try:
        tokenizer = AutoTokenizer.from_pretrained(source, use_fast=False, local_files_only=True)
        if not tokenizer.chat_template or tokenizer.eos_token_id is None:
            raise EvaluationError('Tokenizer requires a chat template and EOS token')
        lengths = []
        for case in cases or []:
            messages = generation_messages(case, system_prompt, language_hints)
            tokens = tokenizer.apply_chat_template(messages, add_generation_prompt=True, truncation=False)
            lengths.append(len(tokens))
        if lengths:
            context_tokens = max(lengths) + settings.max_new_tokens
        else:
            tokenizer.apply_chat_template([{'role': 'user', 'content': 'Preflight'}], add_generation_prompt=True)
        if context_tokens <= 0 or context_tokens > limit:
            raise EvaluationError('Input/context plus output budget exceeds model context limit')
    except Exception as exc:
        if isinstance(exc, ValueError) and str(exc).startswith(('Tokenizer requires', 'Input/context')):
            raise
        raise EvaluationError('Tokenizer preflight failed; install the pinned SentencePiece/Protobuf environment and complete the cache') from None
    return {'status': 'completed', 'model': model, 'revision': revision, 'dtype': settings.dtype,
            'snapshot': str(source), 'packages': versions, 'context_limit': limit,
            'checked_context_tokens': context_tokens, 'parameters': params,
            'memory': memory_check(config, params, settings, context_tokens, environment.min_free_gpu_gib),
            'history_note': 'Fixed fixtures checked; generated-history lengths are checked again at each turn'}


def optional_judge_preflight(model, revision, settings, environment, context_tokens):
    if not model:
        return {'status': 'skipped'}
    try:
        report = model_preflight(model, revision, settings, environment, context_tokens=context_tokens)
        return {**report, 'status': 'pending', 'preflight_status': 'completed',
                'reason': 'Runtime ready; execute with --judge local after generation teardown'}
    except Exception as exc:
        return {'status': 'failed', 'preflight_status': 'failed', 'model': model,
                'revision': revision, 'error': safe_error(exc),
                'reason': 'Local judge unavailable; semantic judgments remain unknown. No API fallback.'}
