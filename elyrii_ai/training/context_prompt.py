"""Context prompts for training rows and gate cases, composed by production code.

With persistent context on, kafka_bridge does not send a chat: it sends one raw
prompt built by ``NativePromptBudget.compose`` (today's date, the context policy
and the recalled records as JSON). Curated rows and gate cases that carry a
``context`` go through that same method, so their format cannot drift from
production's.

A ``context`` is what the bridge passes to ``compose``, with a fixed clock:

    {"now": "2026-05-12T17:40:00Z", "timezone": "Europe/Paris",
     "sections": {"facts": [...], "memories": [...], "moodObservation": {...},
                  "continuity": {"summary": null, "messages": [...]}}}

``sections`` has the shape ``safe_sections`` returns.
"""
import json
from datetime import datetime
from pathlib import Path
from typing import Any, Dict
from zoneinfo import ZoneInfo

from tokenizers import Tokenizer

from elyrii_ai.chat_context import NativePromptBudget

# contextWindow, responseTokens and systemMode of the production tokenizer
# manifest (docs/server/context-rollout.md).
CONTEXT_WINDOW = 4096
RESPONSE_TOKENS = 512
SYSTEM_MODE = "system"
SECTIONS = frozenset({"facts", "memories", "continuity", "moodObservation"})


class InvalidContext(ValueError):
    """A context that production could not have sent, or would not show in full."""


def load_context_budget(source, **kwargs) -> NativePromptBudget:
    """Production's composer with the tokenizer and chat template in ``source``
    (an adapter, base-model or generation-tokenizer directory).

    Mistral 7B directories may only hold a SentencePiece model, converted here.
    Without one (Mistral Nemo, or a production bundle), the same files are read as
    in ``NativePromptBudget.load``. Mistral Nemo keeps its template in the config.
    """
    root = Path(source)
    if (root / "tokenizer.model").is_file():
        from transformers import LlamaTokenizerFast

        fast = LlamaTokenizerFast.from_pretrained(source, legacy=False, **kwargs)
        tokenizer, template = fast.backend_tokenizer, fast.get_chat_template()
        config = {"bos_token": fast.bos_token, "eos_token": fast.eos_token}
    else:
        tokenizer = Tokenizer.from_file(str(root / "tokenizer.json"))
        config = json.loads((root / "tokenizer_config.json").read_text(encoding="utf-8"))
        template_file = root / "chat_template.jinja"
        template = template_file.read_text(encoding="utf-8") if template_file.is_file() else config.get("chat_template")
        if not isinstance(template, str):
            raise ValueError(f"{source} has no single chat template")
    return NativePromptBudget(tokenizer, template, config, "training", "0" * 64,
                              CONTEXT_WINDOW, RESPONSE_TOKENS, SYSTEM_MODE)


def context_clock(context: Any) -> datetime:
    """The context's synthetic ``now``, after checking the context's shape."""
    if not isinstance(context, dict) or set(context) != {"now", "timezone", "sections"}:
        raise InvalidContext("context_needs_now_timezone_and_sections")
    sections = context["sections"]
    if not isinstance(sections, dict) or not sections or not set(sections) <= SECTIONS:
        raise InvalidContext("invalid_context_sections")
    try:
        now = datetime.fromisoformat(context["now"].replace("Z", "+00:00"))
        ZoneInfo(context["timezone"])  # compose would fall back to UTC silently.
    except (ValueError, TypeError, AttributeError, KeyError, OSError) as exc:
        raise InvalidContext("invalid_context_now_or_timezone") from exc
    if now.tzinfo is None:
        raise InvalidContext("invalid_context_now_or_timezone")
    return now


def compose_context_request(budget: NativePromptBudget, system_prompt: str, query: str,
                            context: Dict[str, Any]) -> Dict[str, Any]:
    """The /api/generate body production sends for this message and context.

    Raises InvalidContext if a record would be left out: the reply would then
    use a fact that the prompt does not hold.
    """
    now = context_clock(context)
    sections = context["sections"]
    body, counts = budget.compose(system_prompt, query, sections, now, context["timezone"])
    if counts["droppedRecords"] or counts["selectedMoodObservations"] != bool(sections.get("moodObservation")):
        raise InvalidContext("context_record_left_out_of_prompt")
    return body
