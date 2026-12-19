"""Shared precision policy for Turing and newer CUDA training/evaluation hosts."""
from .run_store import EvaluationError


def native_bf16_supported(torch_module):
    cuda = torch_module.cuda
    return (cuda.is_available() and cuda.get_device_capability()[0] >= 8
            and cuda.is_bf16_supported(including_emulation=False))


def resolve_dtype(requested='auto', device='cuda', torch_module=None):
    if requested not in {'auto', 'float16', 'bfloat16', 'float32'}:
        raise EvaluationError('Unsupported compute dtype')
    if device == 'cpu':
        return 'float32' if requested == 'auto' else requested
    if torch_module is None:
        import torch as torch_module
    if not torch_module.cuda.is_available():
        raise EvaluationError('CUDA is not visible to this process; check host/sandbox access')
    if requested == 'auto':
        return 'bfloat16' if native_bf16_supported(torch_module) else 'float16'
    if requested == 'bfloat16' and not native_bf16_supported(torch_module):
        raise EvaluationError('Native bfloat16 is unavailable; use float16 or auto on Turing GPUs')
    return requested


def validate_sequence_lengths(dataset, limit, split):
    """Training never silently re-truncates prepared examples to fit a smaller GPU."""
    if limit is None:
        return
    if limit <= 1:
        raise ValueError('max_seq_length must be greater than one')
    for index, row in enumerate(dataset):
        if len(row['input_ids']) > limit:
            raise ValueError(
                f'{split} row {index} exceeds max_seq_length={limit}; prepare a new dataset '
                'with MAX_MODEL_LEN set to this limit, preserving assistant supervision')


def tokenizer_source(model, revision=None, local_files_only=False):
    """Resolve remote tokenizers to a pinned directory, including offline use."""
    from pathlib import Path
    if Path(model).is_dir():
        return model
    from huggingface_hub import snapshot_download
    return snapshot_download(
        model, revision=revision, local_files_only=local_files_only,
        allow_patterns=['config.json', 'tokenizer*', 'special_tokens_map.json',
                        'added_tokens.json', 'chat_template*', 'additional_chat_templates/*'])
