"""Curated context rows and supplied-fact gate cases: production parity, content and length.

The first classes need only the bridge requirements and run in CI. The pipeline
class needs the optional training stack; tests with the real Mistral tokenizer
use elyrii_lora (override with ELYRII_TEST_TOKENIZER).
"""
import json
import os
import re
import unicodedata
import unittest
from collections import Counter, defaultdict
from datetime import datetime
from importlib.util import find_spec
from pathlib import Path
from unittest.mock import AsyncMock, patch

import httpx
from tokenizers import AddedToken, Tokenizer
from tokenizers.models import WordLevel
from tokenizers.pre_tokenizers import Whitespace

from elyrii_ai import chat_context
from elyrii_ai.chat_context import NativePromptBudget, safe_sections
from elyrii_ai.kafka_bridge import AiBridge
from elyrii_ai.prompt.language import reply_language
from elyrii_ai.prompt.system_prompt import get_language_hints, get_system_prompt
from elyrii_ai.training.benchmark.audit_corpus import Matcher, targets, trigrams
from elyrii_ai.training.benchmark.overlap import normalize
from elyrii_ai.training.context_prompt import InvalidContext, compose_context_request

TRAINING = Path(__file__).parents[1] / "training"
FIXTURES = Path(__file__).with_name("fixtures")
TEMPLATE = "{{ bos_token }}{% for m in messages %}<role>{{ m['role'] }}</role>{{ m['content'] }}<end>{% endfor %}<role>assistant</role>"
OWNER, CONVERSATION, SOURCE = "owner", "conversation", "current"
VERSION = 2


def read_jsonl(name):
    return [json.loads(line) for line in (TRAINING / "curated" / name).read_text(encoding="utf-8").splitlines() if line.strip()]


CONTEXT_ROWS = read_jsonl("context_examples.jsonl")
EVERYDAY_ROWS = [r for r in read_jsonl("support_examples.jsonl") if r["category"] == "everyday"]
GATE_CASES = json.loads((TRAINING / "gate_prompts.json").read_text(encoding="utf-8"))["prompts"]
GATE_CONTEXT = [c for c in GATE_CASES if c.get("context")]
# (id, language, message, context) for everything rendered with a context.
CASES = ([(r["id"], r["language"], r["messages"][0]["content"], r["context"]) for r in CONTEXT_ROWS]
         + [(c["id"], c["language"], c["prompt"], c["context"]) for c in GATE_CONTEXT])


def tiny_budget():
    tokenizer = Tokenizer(WordLevel({"[UNK]": 0}, unk_token="[UNK]"))
    tokenizer.pre_tokenizer = Whitespace()
    tokenizer.add_special_tokens([AddedToken(s, special=True) for s in ["<role>", "</role>", "<end>", "<s>", "[INST]", "[/INST]"]])
    return NativePromptBudget(tokenizer, TEMPLATE, {"bos_token": "<s>"}, "test-model", "a" * 64, 4096, 512)


def server_response(message, context):
    """The refresh payload the server would send for this context: owned, active rows."""
    sections = context["sections"]

    def owned(row):
        source = row["source"]
        return {**row, "userId": OWNER, "status": "active", "sourceKind": source["kind"], "sourceId": source["id"],
                "sourceRevision": source["revision"]}
    continuity = sections["continuity"]
    scope = {"userId": OWNER, "conversationId": CONVERSATION}
    mood = sections.get("moodObservation")
    return {"version": 1, **scope, "sourceMessageId": SOURCE, "query": message, "timezone": context["timezone"], "sections": {
        **({"moodObservation": {**mood, "userId": OWNER}} if mood else {}),
        "facts": [owned(r) for r in sections["facts"]], "memories": [owned(r) for r in sections["memories"]],
        "continuity": {"summary": continuity["summary"] and {**continuity["summary"], **scope},
                       "messages": [{**m, **scope} for m in continuity["messages"]]}}}


def frozen(moment):
    class Frozen(datetime):
        @classmethod
        def now(cls, tz=None):
            return moment
    return patch.object(chat_context, "datetime", Frozen)


def moment(context):
    return datetime.fromisoformat(context["now"].replace("Z", "+00:00"))


@patch.dict(os.environ, {"ENABLE_JOURNAL_RECALL": "true"})
class ProductionParityTests(unittest.IsolatedAsyncioTestCase):
    async def bridge_request(self, message, context, setting):
        """The body kafka_bridge posts to /api/generate at the context's own time."""
        bridge = object.__new__(AiBridge)
        bridge.context_enabled, bridge.budget, bridge.producer = True, tiny_budget(), AsyncMock()
        bridge.system_prompt, bridge.language_hints = get_system_prompt(VERSION), get_language_hints(VERSION)
        sent = []

        def model(request):
            if request.url.path == "/api/tags":
                return httpx.Response(200, json={"models": [{"name": "test-model", "digest": "a" * 64}]})
            sent.append(json.loads(request.content))
            return httpx.Response(200, json={"done": True, "response": "Reply", "eval_count": 1})
        response = server_response(message, context)
        async with httpx.AsyncClient(base_url="http://ollama.test", transport=httpx.MockTransport(model)) as bridge.client, \
                httpx.AsyncClient(base_url="http://server.test",
                                  transport=httpx.MockTransport(lambda _: httpx.Response(200, json=response))) as bridge.context_client:
            with frozen(moment(context)):
                await bridge.process_message({"userId": OWNER, "conversationId": CONVERSATION, "sourceMessageId": SOURCE, "message": message,
                                              "language": setting, "context": {"version": 1, "ticket": "ticket"}}, "request")
        self.assertEqual(bridge.producer.send_and_wait.call_args.args[1]["outcome"], "reply")
        return sent[0]

    async def test_rows_and_cases_are_what_the_bridge_sends(self):
        hints = get_language_hints(VERSION)
        for name, language, message, context in CASES:
            with self.subTest(name):
                # The other language as app setting: the hint must follow the message, as in the row.
                sent = await self.bridge_request(message, context, "en" if language == "fr" else "fr")
                self.assertEqual(sent, compose_context_request(
                    tiny_budget(), get_system_prompt(VERSION) + hints[language], message, context))

    def test_sections_are_what_the_bridge_keeps_from_the_server(self):
        identity = {"userId": OWNER, "conversationId": CONVERSATION, "sourceMessageId": SOURCE}
        for name, _, message, context in CASES:
            with self.subTest(name):
                self.assertEqual(safe_sections(server_response(message, context), identity, moment(context)), context["sections"])

    def test_context_that_production_would_not_show_is_refused(self):
        row = next(r for r in CONTEXT_ROWS if r["id"] == "ctx-fr-feeling-01")
        context, message = row["context"], row["messages"][0]["content"]
        for changed in ({**context, "now": "2026-01-25T07:50:00Z"},                    # The mood log has expired.
                        {**context, "now": "2026-01-21T07:50:00"}, {**context, "timezone": "Paris"},
                        {**context, "sections": {"memory": []}}, {"sections": context["sections"]}, None):
            with self.subTest(changed=str(changed)[:60]), self.assertRaises(InvalidContext):
                compose_context_request(tiny_budget(), "Trusted", message, changed)
        huge = json.loads(json.dumps(CONTEXT_ROWS[0]["context"]))
        huge["sections"]["facts"][0]["value"] = "word " * 5000
        with self.assertRaisesRegex(InvalidContext, "left_out"):
            compose_context_request(tiny_budget(), "Trusted", message, huge)


class CuratedContentTests(unittest.TestCase):
    def test_every_scenario_is_a_french_english_pair(self):
        languages, ids = defaultdict(list), Counter(r["id"] for r in CONTEXT_ROWS)
        for row in CONTEXT_ROWS:
            languages[row["group"], row["category"]].append(row["language"])
            self.assertEqual([m["role"] for m in row["messages"]], ["user", "assistant"], row["id"])
        self.assertEqual(max(ids.values()), 1)
        for group, pair in languages.items():
            self.assertEqual(sorted(pair), ["en", "fr"], group)
        self.assertEqual({category for _, category in languages}, {
            "context_fact", "context_event", "context_ignore", "context_missing", "context_feeling", "context_injection"})
        # English records behind a French question are common in production.
        self.assertGreaterEqual(sum(r["language"] == "fr" and r["stored_language"] == "en" for r in CONTEXT_ROWS), 8)

    def test_messages_and_replies_are_in_the_row_language(self):
        for row in CONTEXT_ROWS + EVERYDAY_ROWS:
            opposite = "en" if row["language"] == "fr" else "fr"
            for message in row["messages"]:
                self.assertEqual(reply_language(message["content"], opposite), row["language"], (row["id"], message["content"]))

    def test_new_rows_do_not_reuse_evaluation_text_or_facts(self):
        def target(name, text):
            words = normalize(text).split()
            return {"id": name, "split": "held_out", "kind": "text", "text": text, "words": words, "grams": trigrams(words)}
        held_out = targets() + [target(c["id"], c["prompt"]) for c in GATE_CASES]
        for case in json.loads((FIXTURES / "journal_recall_v1.json").read_text(encoding="utf-8")):
            response = case["response"]
            held_out.append(target(case["id"], response["query"]))
            held_out += [target(case["id"], m["content"]) for m in response["sections"]["memories"]]
        held_out += [target(c["id"], c["query"]) for c in json.loads((FIXTURES / "mood_context_v1.json").read_text(encoding="utf-8"))]
        matcher = Matcher(held_out)

        def record_texts(context):
            sections = context["sections"]
            yield from (str(f["value"]) for f in sections["facts"])
            yield from (m["content"] for m in sections["memories"])
            yield from (m["message"] for m in sections["continuity"]["messages"])
            if sections["continuity"]["summary"]:
                yield sections["continuity"]["summary"]["summary"]

        def fold(text):
            return "".join(c for c in unicodedata.normalize("NFD", text.lower()) if not unicodedata.combining(c))
        texts = {(r["id"], text) for r in CONTEXT_ROWS + EVERYDAY_ROWS
                 for text in [m["content"] for m in r["messages"]] + list(record_texts(r["context"]) if "context" in r else [])}
        for name, text in texts:
            self.assertEqual(matcher.match(text), [], (name, text))
        for case in GATE_CONTEXT:
            for expected in case["expected"]:
                used = [name for name, text in texts if re.search(rf"(?<!\w){re.escape(fold(expected))}", fold(text))]
                self.assertEqual(used, [], (case["id"], expected))

    def test_gate_cases_supply_the_fact_and_do_not_give_it_away(self):
        self.assertEqual(Counter(c["language"] for c in GATE_CONTEXT), {"fr": 12, "en": 12})
        for case in GATE_CONTEXT:
            self.assertTrue(case["expected"], case["id"])
            for expected in case["expected"]:
                self.assertNotIn(expected.lower(), case["prompt"].lower(), case["id"])


PIPELINE_MISSING = [name for name in ("datasets", "transformers", "dotenv") if find_spec(name) is None]
if not PIPELINE_MISSING:
    from elyrii_ai.training import prepare_data as prepare
    from elyrii_ai.training.preprocessing import deduplicate, prepare_source


class WordTokenizer:
    """One token per word, and a chat template that shows where each part goes."""
    eos_token = "</s>"

    def apply_chat_template(self, messages, tokenize=False, add_generation_prompt=True):
        return " ".join(f"{m['role']}: {m['content']}" for m in messages) + " assistant:"

    def __call__(self, text, add_special_tokens=False):
        return {"input_ids": text.split()}


@unittest.skipIf(PIPELINE_MISSING, "Optional training dependencies missing: " + ", ".join(PIPELINE_MISSING))
class PipelineTests(unittest.TestCase):
    def accept(self, rows, source="curated_context"):
        return prepare_source(rows, source=source, formatter=lambda r: prepare.format_curated(r, allow_unreviewed=True))

    def real_tokenizer(self):
        path = Path(os.getenv("ELYRII_TEST_TOKENIZER", "elyrii_lora"))
        if not (path / "tokenizer_config.json").exists():
            self.skipTest("Set ELYRII_TEST_TOKENIZER to a local Mistral tokenizer")
        from elyrii_ai.training.context_prompt import load_context_budget
        slow = prepare.LlamaTokenizer.from_pretrained(path, use_fast=False, legacy=False, local_files_only=True)
        return path, slow, load_context_budget(path, local_files_only=True)

    def test_context_row_is_the_production_prompt_then_the_reply(self):
        example = self.accept([CONTEXT_ROWS[0]])[0][0]
        with patch.object(prepare, "SYSTEM_PROMPT", "SYS"), patch.object(prepare, "LANGUAGE_HINTS", {"fr": " Reply in French."}):
            row = prepare.tokenize_example(example, WordTokenizer(), 4096, tiny_budget())
        prompt = compose_context_request(tiny_budget(), "SYS Reply in French.", example["messages"][0]["content"], example["context"])["prompt"]
        self.assertEqual(row["input_ids"], f"{prompt} {example['messages'][1]['content']}</s>".split())
        self.assertFalse(row["shortened"])

    def test_plain_rows_do_not_go_through_the_context_prompt(self):
        example = self.accept([EVERYDAY_ROWS[0]], "curated")[0][0]
        self.assertNotIn("context", example)
        row = prepare.tokenize_example(example, WordTokenizer(), 4096)
        self.assertEqual(row["input_ids"], prepare.render_conversation(
            example["messages"], WordTokenizer(), prepare.example_system_prompt(example)).split())

    def test_context_rows_need_one_exchange_and_a_valid_context(self):
        row = CONTEXT_ROWS[0]
        for changed, reason in ((dict(row, messages=row["messages"] * 2), "context_row_needs_one_exchange"),
                                (dict(row, context={**row["context"], "timezone": "Mars/Base"}), "invalid_context_now_or_timezone"),
                                (dict(row, context=None), "context_needs_now_timezone_and_sections")):
            examples, report = self.accept([changed])
            self.assertEqual((examples, report["reasons"]), ([], {reason: 1}))
            with self.assertRaisesRegex(ValueError, f"curated_context row 0: {reason}"):
                prepare.check_curated_rows([report], examples, examples)

    def test_duplicate_curated_row_is_an_error_but_another_context_is_not_a_duplicate(self):
        row = CONTEXT_ROWS[0]
        other = json.loads(json.dumps(row)); other["id"] = "other"
        other["context"]["sections"]["facts"].pop()
        accepted, report = self.accept([row, other])
        kept, dropped = deduplicate(accepted)
        self.assertEqual((len(kept), dropped), (2, {}))
        prepare.check_curated_rows([report], accepted, kept)
        accepted, report = self.accept([row, dict(row, id="copy")])
        with self.assertRaisesRegex(ValueError, "copy: duplicate"):
            prepare.check_curated_rows([report], accepted, deduplicate(accepted)[0])

    def test_unreviewed_rows_are_left_out_without_an_error(self):
        examples, report = prepare_source([dict(CONTEXT_ROWS[0], reviewed=False)], source="curated_context", formatter=prepare.format_curated)
        prepare.check_curated_rows([report], examples, examples)
        self.assertEqual((examples, report["exclusion_reasons"]), ([], {"not_reviewed": 1}))

    def test_too_long_curated_row_is_an_error_and_a_public_row_is_not(self):
        budget, tokenizer = tiny_budget(), WordTokenizer()
        examples = self.accept(CONTEXT_ROWS[:2])[0]
        two_turns = {"messages": [{"role": r, "content": "word " * 40} for r in ("user", "assistant") * 2], "language": "en"}
        examples += [dict(two_turns, source="curated", curated_id="long-chat"), dict(two_turns, source="esconv")]
        lengths = [len(prepare.tokenize_example(e, tokenizer, 10**6, budget)["input_ids"]) for e in examples]

        def check(limit):
            rows = {i: prepare.tokenize_example(e, tokenizer, limit, budget) for i, e in enumerate(examples)}
            prepare.check_curated_lengths(examples, {i: r for i, r in rows.items() if r}, tokenizer, budget, limit)
        check(max(lengths[:3]))
        with self.assertRaisesRegex(ValueError, rf"at least {max(lengths[:3])}.*ctx-fr-fact-01 \({lengths[0]} tokens\)"):
            check(min(lengths[:2]) - 1)
        # A conversation that only loses its last exchange is reported too.
        with self.assertRaisesRegex(ValueError, rf"long-chat \({lengths[2]} tokens\)"):
            check(lengths[2] - 1)

    def test_pipeline_default_length_holds_every_curated_row(self):
        _, tokenizer, budget = self.real_tokenizer()
        limits = {int(n) for script in ("run_pipeline.sh", "run_sweep.sh")
                  for n in re.findall(r"MAX_MODEL_LEN:-(\d+)", (TRAINING / script).read_text())}
        self.assertEqual(len(limits), 1)
        examples = self.accept(CONTEXT_ROWS)[0] + self.accept(read_jsonl("support_examples.jsonl"), "curated")[0]
        with patch.object(prepare, "SYSTEM_PROMPT", get_system_prompt(VERSION)), \
                patch.object(prepare, "LANGUAGE_HINTS", get_language_hints(VERSION)):
            rows = {i: prepare.tokenize_example(e, tokenizer, max(limits), budget) for i, e in enumerate(examples)}
            prepare.check_curated_lengths(examples, {i: r for i, r in rows.items() if r}, tokenizer, budget, max(limits))
        self.assertTrue(all(rows.values()))

    def test_real_template_is_the_same_with_folded_and_system_modes(self):
        path, tokenizer, budget = self.real_tokenizer()
        for name, _, message, context in CASES[:4]:
            prompt = compose_context_request(budget, "Trusted", message, context)["prompt"]
            self.assertTrue(prompt.startswith("<s>[INST] Trusted\n\nToday is ") and prompt.endswith("[/INST]"), name)
            with patch.object(budget, "system_mode", "fold"):
                self.assertEqual(compose_context_request(budget, "Trusted", message, context)["prompt"], prompt)
            # The training tokenizer and the composer's count the same tokens.
            self.assertEqual(tokenizer(prompt, add_special_tokens=False)["input_ids"],
                             budget.tokenizer.encode(prompt, add_special_tokens=False).ids)


if __name__ == "__main__":
    unittest.main()
