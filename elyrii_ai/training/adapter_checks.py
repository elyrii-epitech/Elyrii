"""Checks that a saved LoRA adapter actually carries a trained update.

A freshly initialised LoRA has lora_A random and lora_B all zero, so its update
B @ A is zero and the "fine-tuned" model is exactly the base model. The July
2026 adapter shipped like that. Everything that saves or exports an adapter
calls ``assert_trained_adapter`` first.
"""

from pathlib import Path
from typing import Dict


class ZeroAdapterError(ValueError):
    """The adapter has no lora_B tensors, or all of them are zero."""


def lora_b_stats(adapter_dir) -> Dict[str, int]:
    from safetensors import safe_open

    path = Path(adapter_dir) / "adapter_model.safetensors"
    if not path.is_file():
        path = Path(adapter_dir) / "model.safetensors"
    total = nonzero = 0
    with safe_open(str(path), framework="pt") as handle:
        for name in handle.keys():
            if "lora_B" not in name:
                continue
            total += 1
            if handle.get_tensor(name).count_nonzero().item() > 0:
                nonzero += 1
    return {"lora_B_tensors": total, "nonzero_lora_B_tensors": nonzero}


def assert_trained_adapter(adapter_dir) -> Dict[str, int]:
    stats = lora_b_stats(adapter_dir)
    if stats["lora_B_tensors"] == 0:
        raise ZeroAdapterError(f"{adapter_dir}: no lora_B tensors found; not a LoRA adapter.")
    if stats["nonzero_lora_B_tensors"] == 0:
        raise ZeroAdapterError(
            f"{adapter_dir}: all {stats['lora_B_tensors']} lora_B tensors are zero, so the adapter "
            "changes nothing. Refusing to use it."
        )
    return stats


def model_lora_b_all_zero(model) -> bool:
    """In-memory version for a PEFT model. Raises if it has no LoRA weights."""
    found = False
    for name, parameter in model.named_parameters():
        if "lora_B" in name:
            found = True
            if parameter.detach().count_nonzero().item() > 0:
                return False
    if not found:
        raise ZeroAdapterError("Model has no lora_B parameters.")
    return True
