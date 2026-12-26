import sys
from pathlib import Path

from transformers import AutoModelForCausalLM, AutoTokenizer
from peft import PeftModel
import torch

# Also works as a plain script: python elyrii_ai/utils/merge_weight.py
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from elyrii_ai.training.adapter_checks import assert_trained_adapter

base_model = "mistralai/Mistral-7B-Instruct-v0.3"
lora_path = "./output/final_lora"

model = AutoModelForCausalLM.from_pretrained(base_model, torch_dtype=torch.bfloat16, device_map="cpu")
tokenizer = AutoTokenizer.from_pretrained(base_model)

# Never merge or export an adapter whose lora_B tensors are all zero.
assert_trained_adapter(lora_path)

# Load LoRA
model = PeftModel.from_pretrained(model, lora_path)

# Merge
model = model.merge_and_unload()

# Save
model.save_pretrained("./elyrii-merged-bf16")
tokenizer.save_pretrained("./elyrii-merged-bf16")