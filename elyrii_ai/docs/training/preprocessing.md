# Training preprocessing

The current preprocessing version is **4**. The sections on EmoBench and row validation
below were written for version 2. Since version 3, ESConv and EmpatheticDialogues rows
are also repaired or filtered; `prepare_report.json` counts each repair and exclusion.

## Curated examples

Version 4 reads two curated files. `support_examples.jsonl` holds plain conversations,
and `context_examples.jsonl` holds questions asked with recalled context, rendered by
the production composer. Both go to the training split only, and each row is repeated
12 times (`--curated_repeat`). See [recalled-context examples](recalled-context.md).

- Rows not marked `"reviewed": true` are left out with a warning.
- A malformed, duplicate or too long curated row stops the run, and so does one that
  would lose an exchange. The error names the rows. Other sources are still shortened or
  dropped, and counted.
- `--skip_curated_context` leaves the context rows out, for a comparison adapter.
  `--skip_curated_everyday` leaves out the 12 everyday French questions.
- `prepare_report.json` gives rows per language, the longest row per source, the curated
  rows per category, the length of the curated rows (`curated_row_tokens`) and the
  tokens in each split.
- The chat format and the vocabulary come from `--model_path`. Mistral 7B and Mistral NeMo
  are supported, and need separate datasets.

Set `MAX_MODEL_LEN` (at least 1,428 with the context rows) and `PROMPT_VERSION=2` when
you call `prepare_data.py` yourself. `run_pipeline.sh` sets 1,536 and 2.

EmoBench EA and EU have different schemas. Preprocessing now selects tasks explicitly and rejects missing choices or empty assistant targets before tokenization. Raw datasets and trained adapters are never modified by this command.

## Task mapping

| Source | Fields | Output per accepted source row |
|---|---|---:|
| EA | `scenario`, `choices`, `label`, `qid` | One `ea_action` question; the existing EA prompt and answer text are preserved |
| EU | `scenario`, `subject`, `emotion_choices`, `emotion_label`, `cause_choices`, `cause_label`, `qid` | One `eu_emotion` and one `eu_cause` question |

Each prompt contains its scenario and the choices for that task. EU questions identify the subject and ask for the emotion or its explanation, respectively. Assistant targets are the exact source label strings, which must occur among the corresponding choices. Choice lists must contain at least two distinct nonblank strings. Scenario, subject (EU), IDs, and labels must be nonblank text. If either EU task is malformed, the whole source row is rejected atomically, with both tasks counted as rejected.

Language behavior is unchanged: `language == "en"` is included, other explicit values are excluded, and a missing language key remains included. No translations are synthesized. Chinese EmoBench rows remain excluded.

`example_id` contains source, zero-based source-row index, and task. EA/EU `group_id` contains source and `qid`; other sources use source plus row index. Unique group IDs are sorted, shuffled with seed 42, and 10% (rounded up) assigned to validation. Both EU tasks always share a split. This is a group split, so example counts and per-source proportions need not be exactly 90/10. It is not a semantic duplicate detector.

## Validation and rejection

`preprocessing.py` contains the CPU-only task contracts, language filter, bounded diagnostic aggregation, and group splitting. All sources must have alternating nonblank user/assistant messages starting with a user, and at least one assistant answer. A final user turn is allowed when prior assistant supervision exists. The template boundary checks this invariant again. Existing post-tokenization supervised-token filtering in `train.py` remains unchanged and is still necessary when truncation removes a target.

Malformed rows do not become generic greeting conversations. ESConv empty dialogs, unknown speakers, invalid turn text, and role-order violations are rejected; artificial initial user greetings are no longer inserted. EmpatheticDialogues invalid turns are not coerced to strings. No merging, reattribution, or repair of ESConv turns is attempted in this fix. Counts and the first 50 source/row/reason diagnostics per source are saved without copying raw conversations into diagnostics.

All four expected source files must exist. Missing files, unreadable files, and invalid JSON fail the command rather than silently skipping a dataset. Structurally invalid individual examples are counted and excluded. An existing output directory is always refused, even if empty. A successful `preprocessing_manifest.json` is written only after both splits and provenance have been saved; an interrupted run without that manifest is incomplete.

## Regenerate

Use an environment with `elyrii_ai/training/requirements.txt` installed and a compatible local tokenizer. On this workspace, the evaluation environment contains CUDA PyTorch, but preprocessing itself runs on CPU. Its SentencePiece version is 0.2.1 (compatible with the installed Protobuf runtime).

```bash
TMPDIR=/mnt/workspace/tmp \
HF_HOME=/mnt/workspace/tmp/elyrii-evaluation/huggingface \
HF_DATASETS_OFFLINE=1 HF_HUB_OFFLINE=1 \
/mnt/workspace/tmp/elyrii-evaluation/venv/bin/python -m elyrii_ai.training.prepare_data \
  --model_path /mnt/workspace/dev/Elyrii/final_lora \
  --local_files_only \
  --data_base_dir /mnt/workspace/dev/Elyrii/datasets \
  --output_dir /mnt/workspace/dev/Elyrii/output/preprocessed_287_2026-11-25
```

That output already exists from the verified regeneration; use a new destination for subsequent runs. `final_lora` supplies tokenizer files only: adapter weights are not loaded or changed.

Outputs:

- `train/`, `val/`: Hugging Face datasets with `input_ids` and `attention_mask`, compatible with the existing training collator.
- `example_provenance.jsonl`: source/task/group/row and split mapping in saved-row order within each split.
- `preprocessing_manifest.json`: source SHA-256 hashes, preprocessing version, Git revision plus dirty flag, exact preprocessing code hashes, package versions, tokenizer vocabulary hash, chat template/system prompt hashes, maximum length, split settings, counts, and bounded rejection diagnostics.

The regenerated artifacts are under ignored `output/`; they are local data artifacts, not repository fixtures. Any older processed training/validation data that included EU via the EA formatter must be regenerated. Keep old artifacts for comparison, and explicitly point a future training run at the new directory. This change does not start training, replace existing outputs, or change a deployed model.

## Verification and tests

See the [25 November corpus verification](../reports/preprocessing/2026-11-25/summary.md) for counts, exclusions and supervision checks.

Run regression tests:

```bash
python -m unittest elyrii_ai.test.test_preprocessing -v
# With optional training dependencies installed; no GPU/model downloads:
python -m unittest elyrii_ai.test.test_preprocessing_integration -v
```

The normal AI test discovery runs these tests; dependency-free contracts run in CPU CI. Integration tests skip only when the optional training stack is absent. The corpus-overlap scanner has also been updated to use the explicit source dispatcher and expanded EU tasks; retain the original pre-fix audit as historical evidence and write new audits to a separate path.
