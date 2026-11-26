# Evaluation setup, preflight and recovery

The evaluator runs locally, defaults to offline model access, and never calls a
paid inference API. Generation, optional scoring, and semantic-judge readiness
have independent durable status. `complete` describes execution, **not** a quality
or safety pass; reports always retain `quality_status: unassessed`.

The [hardware guide](../training/hardware.md) covers the Quadro RTX 5000 VM as
well as the RTX 5080. `--dtype auto` selects FP16 on Turing and native BF16 on
supported newer GPUs; optional judge precision uses the same policy.

## Reproducible environment

The Linux/Python 3.13 environment is pinned in
`elyrii_ai/training/requirements-evaluation.txt`, with a transitive, hash-locked
installation in `requirements-evaluation.lock`. The lock includes the official
PyTorch CUDA wheel index and PyPI. From the repository root, for example:

```bash
export TMPDIR=/mnt/workspace/tmp
export UV_CACHE_DIR=/mnt/workspace/tmp/uv-cache
uv venv --python 3.13 /mnt/workspace/tmp/elyrii-evaluation
uv pip sync --python /mnt/workspace/tmp/elyrii-evaluation/bin/python \
  --index-strategy unsafe-best-match --require-hashes \
  elyrii_ai/training/requirements-evaluation.lock
source /mnt/workspace/tmp/elyrii-evaluation/bin/activate
```

Use a **new** environment directory; do not replace an unrelated existing setup.
The resolver strategy allows version selection across the two trusted indexes;
installation must still match the checked-in hashes. If using pip in a fresh
Python 3.13 virtual environment, `python -m pip install --require-hashes -r
elyrii_ai/training/requirements-evaluation.lock` installs the same locked packages.

Validated runtime components: PyTorch **2.9.1+cu128** (CUDA runtime **12.8**),
Transformers **4.57.2**, PEFT **0.18.0**, bitsandbytes **0.48.2**, SentencePiece
**0.2.1**, Protobuf **5.29.6**, and an RTX 5080. The host driver was **620.70.10**;
`nvidia-smi`'s CUDA compatibility version is not the bundled PyTorch runtime.
SentencePiece and Protobuf are explicit pins because tokenizer compatibility is
part of reproducibility; preflight actually serializes the selected fixtures.
No Gemini package, API key, pandas, or paid service is required by the core CLI.
The optional local Transformers judge can share this runtime; additional judge
backends must declare their own dependencies in #285 instead of becoming core
requirements. CPU-only orchestration CI needs only the benchmark requirements.

## Explicit cache setup and offline execution

For a gated model, obtain access and authenticate with Hugging Face before setup.
Credentials belong in the environment or the Hub credential store, never CLI
arguments, manifests, report names or logs. The evaluator does not serialize the
environment. External exception bodies are omitted because they can embed tokens.

Run one explicit setup download. Replace the revision if your selected adapter
requires a different immutable snapshot:

```bash
python -m elyrii_ai.training.evaluate \
  --paired --adapter_path final_lora \
  --revision c170c708c41dac9275d15a8fff4eca08d52bab71 \
  --language both --subset smoke --dtype auto \
  --cache_dir /mnt/workspace/tmp/elyrii-evaluation/huggingface \
  --temp_dir /mnt/workspace/tmp \
  --preflight_only --download_models
```

Then run the same command without `--download_models` to verify the offline cache.
For generation, replace `--preflight_only` with
`--run_dir elyrii_ai/artifacts/evaluation/my-run --generation_only`.
`--download_models` is rejected outside preflight/setup mode. Both the preflight
and runtime pass explicit cache/offline options; no inference-service fallback
exists. `--cache_dir` is the Hugging Face home directory, with snapshots in `hub/`.
`--temp_dir` configures library temporary files. Atomic checkpoints use sibling
`.pending` files so replacement remains atomic on the run's filesystem.

Preflight checks fixture schema/selection, adapter config and safetensors, package
availability, pinned model access/cache, shard presence/length, tokenizer/template
compatibility, input/output context limits, CUDA execution, the NF4 kernel, free
GPU memory, and writable destinations. It does not load generation weights onto
the GPU. Supported base snapshots use dense safetensors; prequantized snapshots
are rejected. Adapter/model tensor compatibility is checked again during loading.

The memory estimate assumes batch size one, model weights, KV cache, and 2 GiB
of overhead. `--min_free_gpu_gib` can increase the minimum. This is an early check,
not a guarantee against OOM or memory claimed by another process later. Generated
history can grow differently from fixed fixtures; each actual turn checks its
input length again and never silently truncates. Sandbox CUDA invisibility is
reported separately from a host-driver diagnosis.

## Resume and retry

Repeat **the original generation command and options**, adding `--resume`:

```bash
python -m elyrii_ai.training.evaluate \
  --paired --adapter_path final_lora \
  --revision c170c708c41dac9275d15a8fff4eca08d52bab71 \
  --language both --subset smoke --dtype auto \
  --cache_dir /mnt/workspace/tmp/elyrii-evaluation/huggingface \
  --temp_dir /mnt/workspace/tmp \
  --run_dir elyrii_ai/artifacts/evaluation/my-run --generation_only --resume
```

Identity covers generation settings, model/adapter content and revisions, selected
cases and suite hash, exact system prompt hash, Python/package versions, relevant
implementation hashes, and the lifetime attempt limit. Different settings or
modified manifests are rejected before inference. Runtime metadata must also
match before generating new responses. Git revision/dirty status are recorded,
but unrelated doc changes alone do not invalidate a run's source hashes. A fully
completed resume does not load the model or require GPU preflight.

The logical record key is `(case_id, model variant, trial, seed, turn_index)` within
that configuration. Completed responses are reused. Generated-history resumes
reconstruct each model/seed trajectory from **its own** committed earlier replies.
A failed intermediate turn leaves descendants explicitly skipped. Retrying it
successfully unblocks those turns.

`--resume` retries missing/interrupted work. Add `--retry_failed` to retry failed
records. Each invocation makes at most one attempt per eligible record;
`--max_attempts` (default 3, range 1–10) caps the lifetime total, including attempts
interrupted before a response committed. The cap is part of run identity and
cannot be raised in place. Exhaustion remains failed, never successful. Use a new
run for changed settings, dependencies, source implementation, or retry budgets.

Manifests are written with fsync and atomic replacement. Journals append one
checksummed, fsynced terminal record per attempt. Resume repairs only an
**unterminated final write**, preserving its bytes in a `.tail-<hash>` file. A bad
checksum, duplicate/out-of-order attempt, unknown key or malformed committed line
is rejected. The journal may retain multiple failed attempts; exports select one
latest logical row rather than duplicating cases. A POSIX advisory lock prevents
concurrent generation/scoring writers on the same run. These guarantees assume
a local filesystem with working fsync, rename and flock semantics.

## Scoring without regeneration

Core generation runs do not score unless requested. Optional legacy CPU proxies
are available with `--score proxies`; they are not semantic acceptance checks.
Their pinned model downloads can be prepared without loading generation:

```bash
python -m elyrii_ai.training.evaluate \
  --judge_saved elyrii_ai/artifacts/evaluation/my-run --score proxies \
  --cache_dir /mnt/workspace/tmp/elyrii-evaluation/huggingface \
  --temp_dir /mnt/workspace/tmp --preflight_only --download_models

python -m elyrii_ai.training.evaluate \
  --judge_saved elyrii_ai/artifacts/evaluation/my-run --score proxies \
  --cache_dir /mnt/workspace/tmp/elyrii-evaluation/huggingface \
  --temp_dir /mnt/workspace/tmp --retry_failed
```

`--score_only` aliases `--judge_saved`. A scorer has its own configuration identity,
attempt counters, manifest and journal under `scores/<name>/`. Completed scores
are reused; failed loads, exceptions and OOMs retain responses and other scorers'
results. A scoring-only invocation does not load the generation model or modify
its manifest/journal. New scorer configurations need a new scorer name. Historical
#282 schema-v1 artifacts remain readable for scoring/reporting, but generation
resume requires schema v2; no implicit migration rewrites historical evidence.

The Python `score_saved_run` protocol accepts a loader returning a callable over
an entire saved generation row, with optional `close()`. Each result is validated
as finite JSON and persisted before moving to the next response. This is the
integration point for deterministic checks (#284) and the rubric judge (#285).
No deterministic/semantic scores are fabricated by the orchestration layer.

## Optional local judge preflight

Add `--judge_model OWNER/MODEL --judge_revision FULL_COMMIT_SHA` to setup/preflight
or generation/scoring commands. Its `--judge_dtype`, `--judge_quantization`,
`--judge_context_tokens` and `--judge_min_free_gpu_gib` are checked separately.
Use the explicit download step to populate its cache, then run offline. The
runtime defaults to sequential use: generation releases its model, collects
Python objects and empties unused CUDA cache **before** judge preflight/loading.
This permits each stage to budget against the RTX 5080's memory rather than
requiring both models to fit together.

Available judge runtime: semantic status **pending**, awaiting #285's rubric
implementation. Unavailable/cache-missing/incompatible/OOM judge: **failed** with
semantic outcomes still unknown. Generation and other scores remain retained.
A pending or failed requested judge keeps the overall run partial. No remote or
paid API is substituted. `--no_gemini` remains an accepted compatibility flag but
has no effect: the Gemini implementation has been removed.

## Durable reports and status

```text
RUN/
  manifest.json                  generation identity, plan, attempts, state
  generations.jsonl              append-only generation attempts
  requested-stages.json          scoring/semantic stage intent
  semantic-preflight.json        optional judge readiness
  scores/<name>/manifest.json    independent scoring identity and state
  scores/<name>/scores.jsonl     incremental results, including failures
  run-summary.json               combined execution status, quality unassessed
  results.csv                    one latest row per planned generation key
  summary.md                     status and response previews
```

CSV and Markdown are derived from durable records, including missing, failed and
skipped outputs. Regenerate them without any model:

```bash
python -m elyrii_ai.training.evaluate --report_only elyrii_ai/artifacts/evaluation/my-run
```

Exit codes: 0 for completed requested stages, 1 for partial/failed execution, 2 for
CLI usage errors, 130 for interruption. `--output_file` and `--summary_file` choose
exports; paths cannot overwrite durable records. `--no_summary` suppresses Markdown;
`--benchmark_name` labels reports and `--response_preview_chars` controls previews.
Raw artifacts stay ignored; promote reviewed evidence into the dated
[report tree](../reports/index.md). See the [#283 validation report](../reports/evaluation/2026-11-25/resume.md).

## Behavioral scoring

The default scorer is now CPU-only `behavior`; use `--score all` to also run supplementary classifiers. See [behavioral evaluation](behavior.md) for rubrics, human review, denominators and CSV schema v2 migration.
