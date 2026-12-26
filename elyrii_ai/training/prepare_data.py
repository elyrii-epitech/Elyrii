"""
Elyrii Data Preparation Script
==============================

Builds the tokenised train/val splits for the Elyrii LoRA from:

- EmpatheticDialogues: cleaned (spacing, casing, contractions), limited to
  support emotions, cut before listener anecdotes, filtered on reply length and
  capped. It used to be ~94% of rows, with 15-token replies.
- ESConv: real speaker order (consecutive turns merged, the supporter's opening
  dropped instead of pairing it with an invented user "Hi."), cut before
  self-disclosure turns.
- EmoBench EA and EU, with their choices and answers mapped.
- Curated French/English examples (``curated/support_examples.jsonl``): crisis
  and self-harm replies with emergency numbers, replying in the user's
  language, not inventing memories, and everyday French questions.
- Curated context examples (``curated/context_examples.jsonl``): one message
  answered with recalled context, rendered by production's own composer
  (``context_prompt.py``). ``--skip_curated_context`` leaves them out, to train
  the comparison adapter without them; ``--skip_curated_everyday`` leaves out
  the everyday French questions.

Only curated rows marked ``reviewed: true`` train. They always go to train and
are repeated ``--curated_repeat`` times. A curated row that is malformed, a
duplicate or longer than MAX_MODEL_LEN stops the run: it is never dropped.

Every conversation is trimmed to end on an assistant turn and validated before
tokenisation. Exact duplicates are dropped, and train/val are split by source
scenario or conversation, with groups that share an opening merged so no
scenario lands in both. The system prompt is passed as a ``system`` message.
The Mistral v0.3 and Nemo templates, like Ollama's for production ``/api/chat``,
place it in the last user turn.

Outputs: ``train``, ``val`` and a fixed ``val_eval`` subset (frequent eval in
train.py), ``*_messages.jsonl`` for review, ``example_provenance.jsonl``,
``preprocessing_manifest.json`` and ``prepare_report.json``.

Usage:
    python prepare_data.py --output_dir ./data
    # Report only, with before/after counts against an existing processed dir:
    python prepare_data.py --dry_run --allow_unreviewed_curated \\
        --audit_existing ./data --report_file report.json
"""

import os
import argparse
import logging
import json
import random
import re
import statistics
import sys
from collections import Counter, defaultdict
from functools import partial
from typing import Dict, Any, List, Optional

from pathlib import Path
import hashlib
import subprocess
import importlib.metadata
from tqdm import tqdm
from elyrii_ai.training.preprocessing import (
    InvalidExample, ExcludedExample, prepare_source, validate_training_messages,
    grouped_split_indices, clean_dialogue_text, is_personal_anecdote,
    trim_to_assistant_end, truncate_before_assistant, merge_consecutive_turns,
    drop_leading_assistant_turns, content_hash, deduplicate, merge_split_groups,
    stratified_subset, SPACED_PUNCTUATION_RE,
)
from elyrii_ai.prompt.system_prompt import get_system_prompt, get_language_hints
from dotenv import load_dotenv
from elyrii_ai.training.hardware import load_tokenizer, tokenizer_source
from elyrii_ai.training.context_prompt import (
    CONTEXT_WINDOW, RESPONSE_TOKENS, InvalidContext, compose_context_request, context_clock, load_context_budget,
)

# Load environment variables from .env file
load_dotenv()

logging.basicConfig(
    level=logging.INFO, format="%(asctime)s - %(levelname)s - %(message)s"
)
logger = logging.getLogger(__name__)

# --- Constants from Environment ---
# Defaults match the .env.local template
MAX_LENGTH = int(os.getenv("MAX_MODEL_LEN", "4096"))

PROMPT_VERSION = int(os.getenv("PROMPT_VERSION", "1"))
SYSTEM_PROMPT = get_system_prompt(PROMPT_VERSION)
# Per-language "Reply in French." lines, as kafka_bridge appends them (v2+; empty for v1).
LANGUAGE_HINTS = get_language_hints(PROMPT_VERSION)


def example_system_prompt(example: Dict[str, Any]) -> str:
    """The system prompt production would send for this conversation: the
    curated rows carry their language; the public datasets are English."""
    return SYSTEM_PROMPT + LANGUAGE_HINTS.get(example.get("language") or "en", "")
PREPROCESSING_VERSION = 4
CURATED_FILE = Path(__file__).with_name("curated") / "support_examples.jsonl"
CURATED_CONTEXT_FILE = CURATED_FILE.with_name("context_examples.jsonl")
CURATED_SOURCES = ("curated", "curated_context")

# EmpatheticDialogues emotions where the speaker needs support, rather than
# chat about good news. Rows with other emotions are left out to rebalance.
SUPPORT_EMOTIONS = frozenset({
    "afraid", "angry", "annoyed", "anxious", "apprehensive", "ashamed",
    "devastated", "disappointed", "disgusted", "embarrassed", "furious",
    "guilty", "jealous", "lonely", "sad", "terrified",
})


def word_count(text: str) -> int:
    return len(text.split())


def format_empathetic_dialogues(
    example: Dict[str, Any],
    *,
    support_only: bool = True,
    min_reply_words: int = 6,
    min_final_reply_words: int = 10,
) -> Dict[str, Any]:
    """
    Converts an EmpatheticDialogues row to cleaned user/assistant messages.
    Uses the 'conversation' list if available, or falls back to prompt/utterance.
    """
    messages = []
    if "conversation" in example and isinstance(example["conversation"], list) and len(example["conversation"]) > 0:
        # The speaker (user) starts; the listener answers.
        for i, turn in enumerate(example["conversation"]):
            if not isinstance(turn, str) or not turn.strip():
                raise InvalidExample("invalid_conversation_turn")
            role = "user" if i % 2 == 0 else "assistant"
            messages.append({"role": role, "content": clean_dialogue_text(turn)})
    else:
        # Fallback to older format or generic columns
        prompt = example.get("prompt", "")
        utterance = example.get("utterance", "")
        context = example.get("context", "")
        user_content = f"{prompt} (Context: {context})" if context else prompt
        messages = [
            {"role": "user", "content": clean_dialogue_text(user_content)},
            {"role": "assistant", "content": clean_dialogue_text(utterance)},
        ]

    emotion = example.get("emotion")
    if support_only and emotion is not None and emotion not in SUPPORT_EMOTIONS:
        raise ExcludedExample("non_support_emotion")

    repairs = []
    had_reply = any(m["role"] == "assistant" for m in messages)
    messages, cut = truncate_before_assistant(messages, lambda m: is_personal_anecdote(m["content"]))
    if cut:
        repairs.append("cut_at_personal_anecdote")
    trimmed = trim_to_assistant_end(messages)
    if len(trimmed) < len(messages):
        repairs.append("trimmed_trailing_user_turn")
    messages = trimmed
    replies = [m["content"] for m in messages if m["role"] == "assistant"]
    if not replies:
        if had_reply and cut:
            raise ExcludedExample("only_personal_anecdote_replies")
        raise InvalidExample("no_assistant_target")
    if min(map(word_count, replies)) < min_reply_words or word_count(replies[-1]) < min_final_reply_words:
        raise ExcludedExample("short_reply")

    result = {"messages": messages, "repairs": repairs}
    # Conversations from one crowd-sourcing HIT share a scenario prompt.
    if example.get("id"):
        result["group"] = "hit:" + str(example["id"]).split("_conv")[0].removeprefix("hit:")
    return result


def _esconv_dialog(dialog_data) -> List[Any]:
    # The 'dialog' field might be a JSON string or an already-parsed list.
    if isinstance(dialog_data, str):
        try:
            return json.loads(dialog_data)
        except json.JSONDecodeError:
            raise InvalidExample("invalid_dialog_json")
    if isinstance(dialog_data, list):
        return dialog_data
    raise InvalidExample("invalid_dialog_type")


def format_esconv(example: Dict[str, Any]) -> Dict[str, Any]:
    """
    Converts an ESConv row to user/assistant messages in the real speaker order.

    Consecutive turns of one speaker are merged. A supporter opening has no user
    turn to answer, so it is dropped (no invented user greeting). The
    conversation is cut before the first supporter turn that talks about the
    supporter's own life, then trimmed to end on a supporter turn.
    """
    dialog = _esconv_dialog(example.get("dialog", []))
    turns = []
    for turn in dialog:
        if not isinstance(turn, dict):
            raise InvalidExample("invalid_dialog_turn")
        # 'usr' is the seeker, 'sys' is the supporter
        speaker = turn.get("speaker", "")
        if speaker not in {"usr", "sys"}:
            raise InvalidExample("unknown_speaker")
        content = turn.get("text", "")
        if not isinstance(content, str) or not content.strip():
            raise InvalidExample("blank_dialog_turn")
        turns.append({
            "role": "user" if speaker == "usr" else "assistant",
            "content": clean_dialogue_text(content),
            # ESConv labels supporter turns that talk about their own life.
            "disclosure": turn.get("strategy") == "Self-disclosure",
        })

    repairs = []
    merged = merge_consecutive_turns(turns)
    if len(merged) < len(turns):
        repairs.append("merged_consecutive_same_speaker")
    opened = drop_leading_assistant_turns(merged)
    if len(opened) < len(merged):
        repairs.append("dropped_supporter_opening")
    had_reply = any(t["role"] == "assistant" for t in opened)
    kept, cut = truncate_before_assistant(
        opened, lambda t: t["disclosure"] or is_personal_anecdote(t["content"]))
    if cut:
        repairs.append("cut_at_self_disclosure")
    messages = [{"role": t["role"], "content": t["content"]} for t in kept]
    trimmed = trim_to_assistant_end(messages)
    if len(trimmed) < len(messages):
        repairs.append("trimmed_trailing_user_turn")
    if not trimmed:
        if had_reply and cut:
            raise ExcludedExample("only_self_disclosure_replies")
        raise InvalidExample("no_assistant_target")

    situation = example.get("situation")
    group = content_hash(situation if isinstance(situation, str) and situation.strip()
                         else trimmed[0]["content"])
    return {"messages": trimmed, "repairs": repairs, "group": group}


def format_curated(example: Dict[str, Any], *, allow_unreviewed: bool = False,
                   skip_everyday: bool = False) -> Dict[str, Any]:
    """A reviewed, hand-written example from curated/support_examples.jsonl."""
    if skip_everyday and example.get("category") == "everyday":
        raise ExcludedExample("everyday_left_out")
    if example.get("reviewed") is not True and not allow_unreviewed:
        raise ExcludedExample("not_reviewed")
    messages = example.get("messages")
    if not isinstance(messages, list):
        raise InvalidExample("missing_messages")
    messages = [
        {"role": m.get("role"), "content": m.get("content", "").strip() if isinstance(m.get("content"), str) else m.get("content")}
        for m in messages if isinstance(m, dict)
    ]
    result = {"messages": messages, "group": example.get("group") or example.get("id"),
              "language": example.get("language"), "category": example.get("category"),
              "reviewed": example.get("reviewed") is True, "curated_id": example.get("id")}
    if "context" in example:
        # Production sends earlier turns as continuity records, never as chat turns.
        if len(messages) != 2:
            raise InvalidExample("context_row_needs_one_exchange")
        try:
            context_clock(example["context"])
        except InvalidContext as exc:
            raise InvalidExample(str(exc)) from exc
        result["context"] = example["context"]
    return result


def format_custom_dataset(example):
    """
    Example formatter for a generic CSV/JSON dataset.
    Assumes columns 'instruction' and 'response'.
    """
    return {
        "messages": [
            {"role": "user", "content": example["instruction"]},
            {"role": "assistant", "content": example["response"]},
        ]
    }


def reply_prefix(tokenizer) -> str:
    """What the template puts between ``[/INST]`` and a reply: a space for Mistral
    v0.3, nothing for Mistral Nemo."""
    turns = [{"role": "user", "content": "Q"}, {"role": "assistant", "content": "REPLY"}]
    prompt = tokenizer.apply_chat_template(turns[:1], tokenize=False, add_generation_prompt=True)
    text = tokenizer.apply_chat_template(turns, tokenize=False)
    if not text.startswith(prompt) or "REPLY" not in text[len(prompt):]:
        raise ValueError("The chat template does not append replies to the generation prompt")
    return text[len(prompt):text.index("REPLY", len(prompt))]


def render_conversation(messages: List[Dict[str, str]], tokenizer, system_prompt: Optional[str] = SYSTEM_PROMPT) -> str:
    """Render a validated conversation the way production prompts the model.

    The system prompt goes in as a ``system`` message. Mistral's templates
    only place it when the last message is a user turn, so the template renders
    everything up to the final user turn and the final reply is appended in the
    template's own assistant format (see reply_prefix).
    """
    validate_training_messages(messages)
    prefix = list(messages[:-1])
    if system_prompt:
        prefix = [{"role": "system", "content": system_prompt}] + prefix
    text = tokenizer.apply_chat_template(prefix, tokenize=False, add_generation_prompt=True)
    return f"{text}{reply_prefix(tokenizer)}{messages[-1]['content'].strip()}{tokenizer.eos_token}"


def apply_chat_template(
    example: Dict[str, Any], tokenizer
) -> Dict[str, str]:
    """
    Applies the model's chat template, with the system prompt as a system message.

    Args:
        example: Dictionary with 'messages' list.
        tokenizer: The initialized tokenizer.

    Returns:
        Dictionary with 'text' key containing the formatted string.
    """
    messages = example["messages"]
    validate_training_messages(messages)
    return {"text": render_conversation(messages, tokenizer)}


def tokenize_function(
    examples: Dict[str, List[str]], tokenizer
) -> Dict[str, Any]:
    """
    Tokenizes the text content.
    """
    return tokenizer(
        examples["text"],
        truncation=True,
        max_length=MAX_LENGTH,
        padding=False,  # Dynamic padding in DataCollator is more efficient
        add_special_tokens=False,  # The chat template already supplies BOS/EOS.
    )


def render_context_example(example: Dict[str, Any], tokenizer, budget) -> str:
    """Production's raw context prompt for this message, then the reply and EOS,
    as render_conversation ends a plain row."""
    validate_training_messages(example["messages"])
    query, reply = (m["content"] for m in example["messages"])
    try:
        body = compose_context_request(budget, example_system_prompt(example), query, example["context"])
    except InvalidContext as exc:
        raise InvalidContext(f"{example.get('curated_id')}: {exc}") from exc
    return f"{body['prompt']}{reply_prefix(tokenizer)}{reply.strip()}{tokenizer.eos_token}"


def tokenize_example(example: Dict[str, Any], tokenizer, max_length: int, budget=None) -> Optional[Dict[str, Any]]:
    """Render and tokenise without cutting a reply: too-long conversations lose
    their last exchanges instead. Returns None if even one exchange is too long.
    Rows with a context need ``budget``, production's prompt composer."""
    messages = list(example["messages"])
    system_prompt = example_system_prompt(example)
    shortened = False
    while True:
        text = (render_context_example(example, tokenizer, budget) if example.get("context")
                else render_conversation(messages, tokenizer, system_prompt))
        ids = tokenizer(text, add_special_tokens=False)["input_ids"]
        if len(ids) <= max_length or len(messages) <= 2:
            break
        messages = trim_to_assistant_end(messages[:-1])
        shortened = True
    if len(ids) > max_length:
        return None
    return {"input_ids": ids, "attention_mask": [1] * len(ids),
            "messages": messages, "shortened": shortened}


def check_curated_rows(reports, accepted, kept) -> None:
    """Stop if a curated row is malformed or a duplicate. Rows waiting for review
    are left out on purpose and only logged."""
    problems = [f"{r['source']} row {d['row_index']}: {d['reason']}"
                for r in reports if r["source"] in CURATED_SOURCES for d in r["diagnostics"]]
    kept_ids = {e["example_id"] for e in kept}
    problems += [f"{e['curated_id']}: duplicate of another row" for e in accepted
                 if e["source"] in CURATED_SOURCES and e["example_id"] not in kept_ids]
    if problems:
        raise ValueError(f"{len(problems)} curated rows would be dropped:\n  " + "\n  ".join(problems))


def check_curated_lengths(examples, tokenized, tokenizer, budget, max_length: int) -> None:
    """Stop if a curated row was dropped or lost an exchange to MAX_MODEL_LEN."""
    too_long = {}
    for index, example in enumerate(examples):
        if example["source"] in CURATED_SOURCES and (
                index not in tokenized or len(tokenized[index]["messages"]) < len(example["messages"])):
            too_long[example["curated_id"]] = len(tokenize_example(example, tokenizer, sys.maxsize, budget)["input_ids"])
    if too_long:
        raise ValueError(
            f"{len(too_long)} curated rows are longer than MAX_MODEL_LEN={max_length}. Raise it to at least "
            f"{max(too_long.values())}, or shorten: " + ", ".join(f"{k} ({v} tokens)" for k, v in too_long.items()))


# --------------------------------------------------------------------------- #
# Audit: the same counts for an existing processed dir and the new split
# --------------------------------------------------------------------------- #

_TURN_RE = re.compile(r"\[INST\](.*?)\[/INST\](.*?)(?=\[INST\]|$)", re.DOTALL)


def parse_rendered(text: str):
    """(user, assistant-or-None) pairs from a rendered Mistral conversation."""
    pairs = []
    for user, tail in _TURN_RE.findall(text):
        reply = tail.split("</s>")[0].strip() if "</s>" in tail else (tail.strip() or None)
        pairs.append((user.strip(), reply))
    return pairs


def guess_source(pairs, system_prompt: str) -> str:
    """Source of a row from a pipeline that kept no provenance."""
    first = pairs[0][0].replace(system_prompt, "", 1).strip() if pairs else ""
    if "the following choices" in first or first.startswith("Scenario:"):
        return "emobench"
    if "(Context: Problem:" in first or first == "Hi.":
        return "esconv"
    return "empathetic_dialogues"


def audit_rows(rows, tokenizer, system_prompt: str, sources=None, train_keys=None) -> Dict[str, Any]:
    counts = Counter()
    target_tokens, final_target_tokens = [], []
    by_source = Counter()
    for index, row in enumerate(rows):
        ids = list(row["input_ids"])
        text = tokenizer.decode(ids, skip_special_tokens=False)
        pairs = parse_rendered(text)
        source = (sources[index] if sources else None) or guess_source(pairs, system_prompt)
        source = "emobench" if source.startswith("emobench") else source
        by_source[source] += 1
        counts["rows"] += 1
        if train_keys is not None and tuple(ids) in train_keys:
            counts["exact_duplicate_of_train_row"] += 1
        if not pairs:
            counts["unparseable"] += 1
            continue
        if any(reply is not None and not reply for _, reply in pairs):
            counts["blank_assistant_target"] += 1
        if pairs[-1][1] is None:
            counts["ends_on_user_turn"] += 1
        if pairs[0][0].replace(system_prompt, "", 1).strip() == "Hi.":
            counts["first_user_turn_exactly_hi"] += 1
        if system_prompt in pairs[0][0] and len(pairs) > 1:
            counts["system_prompt_in_first_of_several_user_turns"] += 1
        last_with_reply = max((i for i, (_, reply) in enumerate(pairs) if reply), default=None)
        if last_with_reply is not None and system_prompt in pairs[last_with_reply][0]:
            counts["system_prompt_in_last_user_turn"] += 1
        if system_prompt not in text:
            counts["no_system_prompt"] += 1
        replies = [reply for _, reply in pairs if reply]
        for reply in replies:
            counts["assistant_turns"] += 1
            target_tokens.append(len(tokenizer(reply, add_special_tokens=False)["input_ids"]))
            if SPACED_PUNCTUATION_RE.search(reply):
                counts["assistant_turns_spaced_punctuation"] += 1
            if re.match(r"[a-z]", reply):
                counts["assistant_turns_lowercase_start"] += 1
            if is_personal_anecdote(reply):
                counts["assistant_turns_personal_anecdote"] += 1
        if replies:
            final_target_tokens.append(len(tokenizer(replies[-1], add_special_tokens=False)["input_ids"]))
    total = max(1, counts["rows"])
    return {
        "counts": dict(counts),
        "rows_by_source": dict(by_source),
        "share_by_source": {k: round(v / total, 4) for k, v in by_source.items()},
        "assistant_target_tokens_median": statistics.median(target_tokens) if target_tokens else None,
        "final_target_tokens_median": statistics.median(final_target_tokens) if final_target_tokens else None,
    }


def audit_split(train_rows, val_rows, tokenizer, system_prompt, train_sources=None, val_sources=None):
    train_keys = {tuple(r["input_ids"]) for r in train_rows}
    return {
        "train": audit_rows(train_rows, tokenizer, system_prompt, train_sources),
        "val": audit_rows(val_rows, tokenizer, system_prompt, val_sources, train_keys=train_keys),
    }


def audit_existing(data_dir: str, tokenizer, system_prompt: str) -> Dict[str, Any]:
    from datasets import load_from_disk

    data = Path(data_dir)
    sources = defaultdict(list)
    provenance = data / "example_provenance.jsonl"
    if provenance.is_file():
        for line in provenance.read_text().splitlines():
            if line.strip():
                row = json.loads(line)
                sources[row["split"]].append(row["source"])
    train = list(load_from_disk(str(data / "train")))
    val = list(load_from_disk(str(data / "val")))
    return audit_split(train, val, tokenizer, system_prompt,
                       sources.get("train") or None, sources.get("val") or None)


def summarize_examples(examples) -> Dict[str, Any]:
    by_source = Counter(e["source"] for e in examples)
    by_language = Counter(e["language"] for e in examples)
    words = defaultdict(list)
    for e in examples:
        words[e["source"]].extend(word_count(m["content"]) for m in e["messages"] if m["role"] == "assistant")
    total_words = sum(sum(v) for v in words.values()) or 1
    return {
        "rows": len(examples),
        "rows_by_source": dict(by_source),
        "share_of_rows": {k: round(v / max(1, len(examples)), 4) for k, v in by_source.items()},
        "rows_by_language": dict(by_language),
        "share_of_rows_by_language": {k: round(v / max(1, len(examples)), 4) for k, v in by_language.items()},
        "share_of_assistant_words": {k: round(sum(v) / total_words, 4) for k, v in words.items()},
        "median_reply_words_by_source": {k: statistics.median(v) for k, v in words.items() if v},
    }


def load_rows(path: Path) -> List[Dict[str, Any]]:
    if path.suffix == ".parquet":
        import pyarrow.parquet as pq
        return pq.read_table(path).to_pylist()
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def main():
    """Main execution flow for data preparation."""
    parser = argparse.ArgumentParser(description="Prepare dataset for Elyrii training")
    parser.add_argument(
        "--output_dir",
        type=str,
        default="./data",
        help="Where to save the processed dataset",
    )
    parser.add_argument(
        "--model_path",
        type=str,
        default=os.getenv("AI_MODEL", "./model/mistral_7B_instruct_v0.3"),
        help="Path to the base model or HF ID",
    )
    parser.add_argument(
        "--data_base_dir",
        type=str,
        default="./datasets",
        help="Base directory containing the raw local datasets",
    )
    parser.add_argument("--revision", help="Pinned tokenizer revision shared with training/evaluation")
    parser.add_argument("--local_files_only", action="store_true", help="Use cached/local tokenizer files only")
    parser.add_argument("--curated_file", default=str(CURATED_FILE), help="Curated FR/EN examples (JSONL)")
    parser.add_argument("--curated_context_file", default=str(CURATED_CONTEXT_FILE),
                        help="Curated FR/EN examples with recalled context (JSONL)")
    parser.add_argument("--skip_curated_context", action="store_true",
                        help="Leave the context examples out, to train the adapter they are compared with.")
    parser.add_argument("--skip_curated_everyday", action="store_true",
                        help="Leave the everyday French questions out of the curated examples.")
    parser.add_argument("--allow_unreviewed_curated", action="store_true",
                        help="Include curated rows not marked reviewed=true. Dry runs only.")
    parser.add_argument("--curated_repeat", type=int, default=12, help="Times each curated example appears in train.")
    parser.add_argument("--ed_max_conversations", type=int, default=2500,
                        help="Cap on EmpatheticDialogues conversations (-1 for no cap).")
    parser.add_argument("--ed_min_reply_words", type=int, default=6)
    parser.add_argument("--ed_min_final_reply_words", type=int, default=10)
    parser.add_argument("--val_fraction", type=float, default=0.1)
    parser.add_argument("--val_eval_size", type=int, default=400,
                        help="Rows in the fixed val subset for frequent evaluation.")
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--dry_run", action="store_true", help="Build and audit; write only the report.")
    parser.add_argument("--audit_existing", help="Processed dir (train/, val/) to audit as the 'before' state.")
    parser.add_argument("--report_file", help="JSON report path (default: <output_dir>/prepare_report.json).")
    args = parser.parse_args()
    if args.allow_unreviewed_curated and not args.dry_run:
        parser.error("--allow_unreviewed_curated is for dry runs; mark reviewed rows reviewed=true instead")
    output = Path(args.output_dir)
    if output.exists() and not args.dry_run:
        raise FileExistsError(f"Use a new output directory; refusing to overwrite {output}")
    if args.dry_run and not args.report_file:
        parser.error("--dry_run needs --report_file")

    source_specs = [
        ("empathetic_dialogues", Path(args.data_base_dir) / "Jithendra-k_EmpatheticDialogues/train-00000-of-00001.parquet",
         partial(format_empathetic_dialogues, min_reply_words=args.ed_min_reply_words,
                 min_final_reply_words=args.ed_min_final_reply_words)),
        ("emobench_ea", Path(args.data_base_dir) / "SahandSab_EmoBench/EA.jsonl", None),
        ("emobench_eu", Path(args.data_base_dir) / "SahandSab_EmoBench/EU.jsonl", None),
        ("esconv", Path(args.data_base_dir) / "giliit_esconv/train-00000-of-00001.parquet", format_esconv),
        ("curated", Path(args.curated_file),
         partial(format_curated, allow_unreviewed=args.allow_unreviewed_curated,
                 skip_everyday=args.skip_curated_everyday)),
    ]
    if not args.skip_curated_context:
        source_specs.append(("curated_context", Path(args.curated_context_file),
                             partial(format_curated, allow_unreviewed=args.allow_unreviewed_curated)))
    examples, reports = [], []
    for source, path, formatter in source_specs:
        if not path.is_file():
            raise FileNotFoundError(f"Required source missing: {path}")
        accepted, report = prepare_source(load_rows(path), source=source, formatter=formatter)
        repairs = Counter(r for e in accepted for r in e.pop("repairs", []))
        report.update(path=str(path.relative_to(args.data_base_dir)) if path.is_relative_to(args.data_base_dir) else str(path),
                      sha256=hashlib.sha256(path.read_bytes()).hexdigest(), repairs=dict(repairs))
        reports.append(report)
        examples.extend(accepted)
        logger.info("%s: %s accepted rows, %s rejected, %s excluded, %s examples",
                    source, report['accepted_rows'], report['rejected_rows'],
                    report['excluded_rows'], report['accepted_examples'])
    for report in reports:
        if report["source"] in CURATED_SOURCES and report["exclusion_reasons"].get("not_reviewed"):
            logger.warning("%d %s rows are not marked reviewed=true and were left out. Review %s.",
                           report["exclusion_reasons"]["not_reviewed"], report["source"], report["path"])

    accepted = examples
    examples, duplicates = deduplicate(accepted)
    check_curated_rows(reports, accepted, examples)
    ed = sorted((e for e in examples if e["source"] == "empathetic_dialogues"), key=lambda e: e["example_id"])
    ed_dropped_over_cap = 0
    if 0 <= args.ed_max_conversations < len(ed):
        keep = {e["example_id"] for e in random.Random(args.seed).sample(ed, args.ed_max_conversations)}
        ed_dropped_over_cap = len(ed) - len(keep)
        examples = [e for e in examples if e["source"] != "empathetic_dialogues" or e["example_id"] in keep]
    if not examples:
        raise ValueError("No usable training examples")
    merged_groups = merge_split_groups(examples)
    indices = grouped_split_indices(examples, args.val_fraction, args.seed,
                                    key="split_group", train_only_sources=set(CURATED_SOURCES))

    tokenizer_dir = tokenizer_source(args.model_path, args.revision, args.local_files_only)
    tokenizer = load_tokenizer(tokenizer_dir)
    if tokenizer.pad_token is None:
        tokenizer.pad_token = tokenizer.eos_token

    report: Dict[str, Any] = {"preprocessing_version": PREPROCESSING_VERSION, "args": vars(args),
                              "max_length": MAX_LENGTH}
    if args.audit_existing:
        logger.info("Auditing existing processed data in %s", args.audit_existing)
        report["before"] = audit_existing(args.audit_existing, tokenizer, SYSTEM_PROMPT)

    budget = (load_context_budget(tokenizer_dir, local_files_only=True)
              if any(e.get("context") for e in examples) else None)
    # Validate, render and tokenise. Every example is checked again at the
    # template boundary.
    tokenized, dropped_too_long, shortened = {}, Counter(), Counter()
    for index, example in enumerate(tqdm(examples, desc="Rendering and tokenising")):
        row = tokenize_example(example, tokenizer, MAX_LENGTH, budget)
        if row is None:
            dropped_too_long[example["source"]] += 1
            continue
        shortened[example["source"]] += row.pop("shortened")
        tokenized[index] = row
    check_curated_lengths(examples, tokenized, tokenizer, budget, MAX_LENGTH)
    lengths = defaultdict(list)
    for index, row in tokenized.items():
        lengths[examples[index]["source"]].append(len(row["input_ids"]))
    splits = {split: [i for i in selected if i in tokenized] for split, selected in indices.items()}
    curated_train = [i for i in splits["train"] if examples[i]["source"] in CURATED_SOURCES]
    splits["train"] = splits["train"] + curated_train * max(0, args.curated_repeat - 1)
    val_eval_positions = stratified_subset([examples[i]["source"] for i in splits["val"]],
                                           args.val_eval_size, args.seed)
    splits["val_eval"] = [splits["val"][p] for p in val_eval_positions]

    def rows_for(split):
        return [tokenized[i] for i in splits[split]]

    def sources_for(split):
        return [examples[i]["source"] for i in splits[split]]

    train_groups = {examples[i]["split_group"] for i in splits["train"]}
    val_groups = {examples[i]["split_group"] for i in splits["val"]}
    report["pipeline"] = {
        "sources": reports,
        "dropped_exact_duplicates": duplicates,
        "ed_dropped_over_cap": ed_dropped_over_cap,
        "groups_merged_by_shared_opening": merged_groups,
        "split_groups_in_both_train_and_val": len(train_groups & val_groups),
        "dropped_too_long": dict(dropped_too_long),
        "shortened_to_fit_max_length": dict(shortened),
        "longest_row_tokens": {source: max(tokens) for source, tokens in lengths.items()},
        # Per base model: each has its own vocabulary.
        "curated_row_tokens": {source: {"min": min(tokens), "median": statistics.median(tokens), "max": max(tokens)}
                               for source, tokens in lengths.items() if source in CURATED_SOURCES},
        "curated_rows_in_train": len(curated_train),
        "curated_rows_by_category": dict(Counter(examples[i]["category"] for i in curated_train)),
        "curated_repeat": args.curated_repeat,
    }
    for split in ("train", "val"):
        report[split] = summarize_examples(
            [{"source": examples[i]["source"], "language": examples[i].get("language") or "en",
              "messages": tokenized[i]["messages"]} for i in splits[split]])
        report[split]["tokens"] = sum(len(tokenized[i]["input_ids"]) for i in splits[split])
    report["val_eval_rows"] = len(splits["val_eval"])
    logger.info("Auditing the new split")
    report["after"] = audit_split(rows_for("train"), rows_for("val"), tokenizer, SYSTEM_PROMPT,
                                  sources_for("train"), sources_for("val"))

    report_file = Path(args.report_file) if args.report_file else output / "prepare_report.json"
    if args.dry_run:
        logger.info("Dry run: nothing written to %s", output)
    else:
        from datasets import Dataset

        project = Path(__file__).resolve().parents[2]

        def git(*arguments):
            return subprocess.check_output(['git', *arguments], cwd=project, text=True).strip()

        code_files = [Path(__file__), Path(__file__).with_name('preprocessing.py'),
                      Path(__file__).with_name('context_prompt.py'), project / 'elyrii_ai' / 'chat_context.py']
        manifest = {
            'preprocessing_version': PREPROCESSING_VERSION, 'status': 'complete',
            'git_revision': git('rev-parse', 'HEAD'), 'git_dirty': bool(git('status', '--porcelain')),
            'code_sha256': {str(p.relative_to(project)): hashlib.sha256(p.read_bytes()).hexdigest() for p in code_files},
            'sources': reports, 'tokenizer_source': args.model_path, 'tokenizer_revision': args.revision,
            'tokenizer_sha256': hashlib.sha256(json.dumps(tokenizer.get_vocab(), sort_keys=True).encode()).hexdigest(),
            'chat_template_sha256': hashlib.sha256(tokenizer.get_chat_template().encode()).hexdigest(),
            'system_prompt_sha256': hashlib.sha256(SYSTEM_PROMPT.encode()).hexdigest(),
            'prompt_version': PROMPT_VERSION, 'language_hints': LANGUAGE_HINTS,
            'system_prompt_placement': 'system_message_in_last_user_turn',
            'context_prompt': {'composer': 'chat_context.NativePromptBudget.compose', 'window': CONTEXT_WINDOW,
                               'response_tokens': RESPONSE_TOKENS} if budget else None,
            'max_length': MAX_LENGTH, 'truncation': False,
            'split': {'method': 'seeded_source_group_merged_by_opening', 'seed': args.seed,
                      'validation_group_fraction': args.val_fraction, 'train_only_sources': list(CURATED_SOURCES),
                      'train_examples': len(splits['train']), 'val_examples': len(splits['val']),
                      'val_eval_examples': len(splits['val_eval'])},
            'accepted_examples': len(examples), 'empty_assistant_targets': 0,
            'pipeline': report['pipeline'],
            'packages': {name: importlib.metadata.version(name) for name in
                         ('datasets', 'transformers', 'sentencepiece', 'pyarrow')},
        }
        output.mkdir(parents=True, exist_ok=False)
        for split in ("train", "val", "val_eval"):
            Dataset.from_dict({
                "input_ids": [r["input_ids"] for r in rows_for(split)],
                "attention_mask": [r["attention_mask"] for r in rows_for(split)],
            }).save_to_disk(str(output / split))
            with (output / f"{split}_messages.jsonl").open("w", encoding="utf-8") as handle:
                for i in splits[split]:
                    context = {"context": examples[i]["context"]} if examples[i].get("context") else {}
                    handle.write(json.dumps({"example_id": examples[i]["example_id"], "source": examples[i]["source"],
                                             **context, "messages": tokenized[i]["messages"]}, ensure_ascii=False) + "\n")
        with (output / 'example_provenance.jsonl').open('w') as handle:
            for split in ("train", "val", "val_eval"):
                for i in splits[split]:
                    handle.write(json.dumps(dict({k: examples[i][k] for k in
                                                  ('example_id', 'group_id', 'split_group', 'source', 'source_row', 'task')},
                                                 split=split)) + '\n')
        (output / 'preprocessing_manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
        logger.info("Saved %s train, %s validation and %s val_eval examples to %s",
                    len(splits['train']), len(splits['val']), len(splits['val_eval']), output)

    report_file.parent.mkdir(parents=True, exist_ok=True)
    report_file.write_text(json.dumps(report, indent=2, ensure_ascii=False, default=str) + "\n")
    logger.info("Report written to %s", report_file)


if __name__ == "__main__":
    main()
