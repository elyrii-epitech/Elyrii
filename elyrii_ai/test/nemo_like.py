"""A small tokenizer with Mistral Nemo's file layout and chat format, for tests.

Nemo ships only a fast tokenizer.json, keeps its template in tokenizer_config.json,
and puts no space after ``[INST]`` or ``[/INST]``. The vocabulary here is learned
from ``texts``: token counts say nothing about the real model.

Set ELYRII_TEST_NEMO_TOKENIZER to a directory with the real tokenizer.json and
tokenizer_config.json to run the same tests on them.
"""
import json
import os
from pathlib import Path

from tokenizers import Tokenizer, decoders, models, pre_tokenizers, trainers

from elyrii_ai.chat_context import MOOD_POLICY, POLICY

SPECIALS = ["<unk>", "<s>", "</s>", "[INST]", "[/INST]"]
CHAT_TEMPLATE = (
    "{% if messages[0].role == 'system' %}{% set system = messages[0].content + '\\n\\n' %}"
    "{% set messages = messages[1:] %}{% endif %}<s>{% for m in messages %}"
    "{% if m.role == 'user' %}[INST]{{ system if loop.last and system }}{{ m.content }}[/INST]"
    "{% else %}{{ m.content }}</s>{% endif %}{% endfor %}")


def write_nemo_like_tokenizer(folder, texts=()):
    """Write the tokenizer files to ``folder`` and return it."""
    backend = Tokenizer(models.BPE())
    backend.pre_tokenizer = pre_tokenizers.ByteLevel(add_prefix_space=False)
    backend.decoder = decoders.ByteLevel()
    # The policies are in every prompt, and a mood record has its own token budget.
    backend.train_from_iterator([POLICY, MOOD_POLICY] * 20 + list(texts), trainers.BpeTrainer(
        vocab_size=4000, special_tokens=SPECIALS, show_progress=False,
        initial_alphabet=pre_tokenizers.ByteLevel.alphabet()))
    folder = Path(folder)
    backend.save(str(folder / "tokenizer.json"))
    (folder / "config.json").write_text(json.dumps({"model_type": "mistral", "transformers_version": "4.43.0.dev0"}))
    (folder / "tokenizer_config.json").write_text(json.dumps({
        "tokenizer_class": "PreTrainedTokenizerFast", "bos_token": "<s>", "eos_token": "</s>", "unk_token": "<unk>",
        "added_tokens_decoder": {"3": {"content": "[INST]", "special": True}}, "chat_template": CHAT_TEMPLATE}))
    return folder


def nemo_tokenizer_folder(folder, texts=()):
    """The real tokenizer directory if one is configured, else a synthetic one in ``folder``."""
    real = os.getenv("ELYRII_TEST_NEMO_TOKENIZER")
    return Path(real) if real else write_nemo_like_tokenizer(folder, texts)
