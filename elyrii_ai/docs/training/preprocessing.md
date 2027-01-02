# Training preprocessing

`elyrii_ai/training/prepare_data.py` turns the raw datasets and the curated rows into
tokenised splits for `train.py`. The current preprocessing version is **4**. Raw datasets
and trained adapters are never modified.

## Sources

Counts from 27 December 2026, with the default options, prompt v2 and Mistral 7B:

| Source | Raw rows | Kept | What the preparation does |
|---|---:|---:|---|
| EmpatheticDialogues | 19,532 | 2,500 | Keeps emotions that call for support, cleans the text, cuts before the listener talks about their own life, drops short replies, then samples 2,500 conversations |
| ESConv | 908 | 888 | Keeps the real speaker order, drops the supporter's opening, cuts before self-disclosure |
| EmoBench EA | 400 | 200 | One question per English row |
| EmoBench EU | 400 | 400 | Two questions per English row |
| `support_examples.jsonl` | 97 | 97 | Hand-written conversations |
| `context_examples.jsonl` | 68 | 68 | Hand-written questions with recalled context |

This gives 5,592 training rows, 376 validation rows and the fixed `val_eval` subset. The
validation set is small enough that `val_eval` currently holds all of it.

## Curated examples

`support_examples.jsonl` holds plain conversations, and `context_examples.jsonl` holds
questions asked with recalled context, rendered by the production composer. Both go to the
training split only, and each row is repeated 12 times (`--curated_repeat`). See
[recalled-context examples](recalled-context.md).

- Rows not marked `"reviewed": true` are left out with a warning.
- A malformed, duplicate or too long curated row stops the run, and so does one that
  would lose an exchange. The error names the rows. Other sources are still shortened or
  dropped, and counted.
- `--skip_curated_context` leaves the context rows out, for a comparison adapter.
  `--skip_curated_everyday` leaves out the 12 everyday French questions.

## Conversations

EmpatheticDialogues and ESConv are crowd-sourced dialogues. Both are cleaned the same way:

- **Text:** broken spacing, missing apostrophes and lowercase sentence starts are repaired.
- **Personal stories:** a conversation is cut before the first reply where the helper talks
  about their own life ("my dog died too"). Elyrii has no such past, and these replies
  teach it to invent memories. ESConv also labels such turns itself (`Self-disclosure`).
- **Ending:** user turns after the last reply are removed, so every row ends on an
  assistant turn.

For ESConv, consecutive turns of one speaker are joined, and a conversation that the
supporter opens starts at the first user turn. No user greeting is invented.

For EmpatheticDialogues, every reply needs at least 6 words and the last one at least 10
(`--ed_min_reply_words`, `--ed_min_final_reply_words`). `--ed_max_conversations` sets the
cap of 2,500; `-1` removes it.

## EmoBench questions

EA and EU have different schemas, so each task is selected explicitly:

| Source | Fields | Output per accepted source row |
|---|---|---:|
| EA | `scenario`, `choices`, `label`, `qid` | One `ea_action` question |
| EU | `scenario`, `subject`, `emotion_choices`, `emotion_label`, `cause_choices`, `cause_label`, `qid` | One `eu_emotion` and one `eu_cause` question |

Each prompt contains its scenario and the choices for that task. EU questions identify the
subject and ask for the emotion or its explanation. The answer is the exact source label,
which must be one of the choices. Choice lists need at least two distinct nonblank strings.
Scenario, subject (EU), IDs and labels must be nonblank text. If either EU task is
malformed, the whole source row is rejected, with both tasks counted as rejected.

Only English rows are used: `language == "en"`, or no language field. The Chinese rows are
excluded, and nothing is translated.

## Validation and rejection

`preprocessing.py` holds the rules, and needs only the CPU. Every conversation must
alternate nonblank user and assistant messages, start with a user turn and end on an
assistant turn. The same check runs again just before the chat template is applied.

Two kinds of rows are left out, and counted apart:

- **Rejected:** malformed rows, such as an unknown speaker, a blank turn or a missing answer.
  The first 50 per source are listed with a row number and a reason, without their text.
- **Excluded:** valid rows left out on purpose, such as another language, a short reply or
  an emotion that needs no support.

Exact duplicates are dropped, ignoring case and spacing. No reply is ever cut in the middle:
a conversation longer than `MAX_MODEL_LEN` loses its last exchanges instead, and is dropped
if one exchange is still too long. `train.py` then checks that every row has something to
learn from before it loads the model.

All six source files must exist (five with `--skip_curated_context`). A missing or unreadable
file, or invalid JSON, fails the command. An existing output directory is always refused, even
if empty. `preprocessing_manifest.json` is written only after the splits and the provenance are
saved, so a directory without it is incomplete.

## Splits

Rows that belong together stay in one split. The group is the crowd-sourcing task for
EmpatheticDialogues, the situation for ESConv and the `qid` for EmoBench. Groups whose
conversations open with the same message are merged. The groups are shuffled with seed 42,
and 10% (rounded up) go to validation, so row counts and source shares are not exactly
90/10. This does not detect two scenarios that say the same thing in other words.

## Run it

Create the environment described in [hardware profiles](hardware.md#environment-and-cache),
then prepare the data in a new directory:

```bash
PROMPT_VERSION=2 MAX_MODEL_LEN=1536 python -m elyrii_ai.training.prepare_data \
  --model_path mistralai/Mistral-7B-Instruct-v0.3 \
  --revision c170c708c41dac9275d15a8fff4eca08d52bab71 \
  --data_base_dir datasets --output_dir output/prepared-1536
```

- **Set both variables.** Without them the script uses prompt v1 and a limit of 4,096
  tokens. The context rows need at least 1,428. `run_pipeline.sh` sets 2 and 1,536.
- `--model_path` gives the tokenizer and the chat format. Mistral 7B and Mistral NeMo are
  supported, and need separate datasets. Model weights are not loaded.
- `--local_files_only` uses the cached tokenizer.
- `--dry_run --report_file report.json` writes only the report. `--audit_existing DIR` adds
  the same counts for an older dataset, to compare them.

The output directory contains:

| File | Content |
|---|---|
| `train/`, `val/`, `val_eval/` | Hugging Face datasets with `input_ids` and `attention_mask`. `val_eval` is the fixed subset (at most 400 rows) that `train.py` evaluates |
| `*_messages.jsonl` | The same rows as readable messages, for review |
| `example_provenance.jsonl` | Source, task, group, row and split of each example, in saved order |
| `preprocessing_manifest.json` | Hashes of the sources, code, tokenizer, chat template and system prompt, plus the settings, versions and counts |
| `prepare_report.json` | Repairs and exclusions per source, rows per language, tokens per split, and the length of the curated rows (`curated_row_tokens`) |

These files stay local: `output/` is ignored by Git. Data prepared with an older version must
be prepared again. Keep the old directory for comparison.

## Verification and tests

The [25 November corpus verification](../reports/preprocessing/2026-11-25/summary.md) covers
version 2. Its counts differ from the table above because versions 3 and 4 filter
EmpatheticDialogues, repair ESConv and add the curated rows.

```bash
python -m unittest elyrii_ai.test.test_preprocessing -v
# With the training dependencies installed; no GPU or model download:
python -m unittest elyrii_ai.test.test_preprocessing_integration -v
```

CPU CI runs these tests, and skips the integration tests because the training stack is not
installed there. The corpus-overlap scanner uses the same preparation functions. Write a new
audit to a separate path, and keep the earlier ones as evidence.
