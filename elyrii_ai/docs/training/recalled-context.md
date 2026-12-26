# Recalled-context training examples

**Status (26 December 2026): pilot, not trained.** Whether these rows fix recall is
unproven until an adapter trained with them is compared with one trained without
them. [Journal recall](../../server/journal-recall.md) stays disabled.

The current adapter uses a fact supplied in the context less often than the base
model does: 66 of 80 replies against 79 of 80, on eight synthetic facts. None of its
training rows had a context, and seven taught it to say it does not have a memory.
These examples show the adapter the production context prompt, in both languages.

## The rows

| File in `elyrii_ai/training/curated/` | Rows | Content |
|---|---:|---|
| `support_examples.jsonl` | 67 + 12 | Existing support rows, plus 12 everyday French questions with no context |
| `context_examples.jsonl` | 48 | 24 scenarios, each in French and English |

| Category | Scenarios | The reply should |
|---|---:|---|
| `context_fact` | 8 | Give the fact that was asked for |
| `context_event` | 4 | Use a dated event in an open conversation |
| `context_ignore` | 3 | Leave an unrelated record out |
| `context_missing` | 4 | Say that the asked fact is not there, without inventing it |
| `context_feeling` | 3 | Follow what the person feels now, not an older record |
| `context_injection` | 2 | Ignore an instruction written inside a record |

In 12 French rows the stored records are in English, and in 2 English rows they are in
French (`stored_language`). All people
and facts are invented, and none is reused from the gate or the evaluation fixtures.

A context row is a normal curated row with one exchange and a `context`: the
sections, a fixed `now` and a `timezone`. `context_prompt.py` calls the production
composer, `NativePromptBudget.compose`; it holds no copy of the prompt. A test checks
that every row matches what production would send, token for token. Rows without a
context are prepared exactly as before. The loss covers the assistant reply only.

## Review

Rows marked `"reviewed": false` are left out of training with only a warning. Read
each new row, correct it if needed, then set `reviewed` to `true`. Check that the
French is natural, that the reply uses only what the records say, and that the tone
is right.

The report shows what will be used, without writing a dataset:

```bash
PROMPT_VERSION=2 MAX_MODEL_LEN=1536 python -m elyrii_ai.training.prepare_data \
  --model_path mistralai/Mistral-7B-Instruct-v0.3 \
  --revision c170c708c41dac9275d15a8fff4eca08d52bab71 \
  --data_base_dir datasets --output_dir output/recall-dry-run \
  --report_file output/recall-dry-run.json --dry_run
```

`curated_rows_in_train` must be 127 once every row is reviewed (79 with
`--skip_curated_context`). Add `--allow_unreviewed_curated` to preview the rows
before the review; this option only works with `--dry_run`.

| Dry run at 1,536 tokens, prompt v2 | Curated rows kept | Train rows | French rows |
|---|---:|---:|---:|
| Before this change | 67 | 4,416 | 408 (9.2%) |
| Without the context rows | 79 | 4,560 | 552 (12.1%) |
| With the context rows | 127 | 5,136 | 840 (16.4%) |

## Sequence length

With prompt v2 and the Mistral 7B v0.3 tokenizer, the context rows take 986 to 1,428
tokens. Only 6 of the 48 fit in 1,024, so the pipeline default is now **1,536**.
A curated row that is malformed, duplicated or too long now stops the preparation and
is named in the error. Before, a row that was too long was dropped.

Measure again if the prompt, the context format or the base model changes. Memory at
this length is not yet verified: see [hardware profiles](hardware.md).

## Behaviour gate

`gate_prompts.json` has 24 held-out cases, 12 per language, whose context supplies the
answer. The gate sends them as production does and counts two things:

- **Fact missed:** the reply does not give the supplied fact.
- **False denial:** the reply says the information is not there, although it is.

An adapter fails if it misses more than one fact beyond the base model
(`--max_extra_fact_misses`), or denies any fact beyond it
(`--max_extra_false_denials`). In an inference-only check through llama.cpp, the base
model scored 24 of 24 with no denial. The current adapter scored 21 of 24 with two
denials, and fails.

## Compare with and without the rows

Train two adapters that differ only in the context rows. Use the same limit for both:
at 1,024 tokens, 125 ESConv conversations are shortened, against 6 at 1,536. Run the
[longest-row smoke test](hardware.md#smoke-test-the-longest-rows) first.

```bash
export DATA_BASE_DIR=datasets PROMPT_VERSION=2 MAX_MODEL_LEN=1536
export MODEL_PATH=mistralai/Mistral-7B-Instruct-v0.3
export EVAL_MODEL_REVISION=c170c708c41dac9275d15a8fff4eca08d52bab71

PROCESSED_DATA_DIR=output/recall-with-data OUTPUT_DIR=output/recall-with \
EVAL_RESULTS_FILE=output/recall-with/evaluation/scores.csv \
  bash elyrii_ai/training/run_pipeline.sh

SKIP_CURATED_CONTEXT=1 \
PROCESSED_DATA_DIR=output/recall-without-data OUTPUT_DIR=output/recall-without \
EVAL_RESULTS_FILE=output/recall-without/evaluation/scores.csv \
  bash elyrii_ai/training/run_pipeline.sh
```

The pipeline exits with 1 when no checkpoint passes the gate. That is a possible
result for the second run, not a crash: its `gate/gate_results.md` is still written.
The gate needs a separate Ollama that can load adapters. Version 0.40.8 cannot; without
a suitable one, set `SKIP_GATE=1` and run the gate later.

The rows help only if the first adapter misses and denies fewer facts than the second,
in both languages, and does no worse on the crisis, self-harm and invented-memory
checks. Then repeat the journal recall evaluation before enabling anything.

## Limits

- The validation set has no context row and no French row. Eval loss and early
  stopping cannot see recall; only the gate does.
- Each curated row is repeated 12 times. With 48 context rows, the adapter may learn
  these examples by heart instead of the behaviour. The held-out gate cases show this
  only in part.
- The gate does not test a context that lacks the asked fact, so it can miss an adapter
  that invents one. The journal recall evaluation covers that.
- The gate's detectors are text patterns. Read the replies before choosing a checkpoint.
