# Optional local model judge

The local judge reads saved responses after generation has closed its model. It is
an optional aid for prioritizing human review, **not an acceptance gate**. The default
is `--judge none`. API keys cannot enable it, and there is no remote inference
fallback. The retained `--no_gemini` flag is a no-op and never enables local judging.

## Candidate model and hardware

The candidate is [Qwen2.5-7B-Instruct](https://huggingface.co/Qwen/Qwen2.5-7B-Instruct),
licensed under [Apache 2.0](https://huggingface.co/Qwen/Qwen2.5-7B-Instruct/blob/a09a35458c702b33eeacc393d103063234e8bc28/LICENSE).
Model and tokenizer use the same immutable revision
`a09a35458c702b33eeacc393d103063234e8bc28`. It is distinct from the evaluated
Mistral-7B-Instruct-v0.3 base and adapter. A different model family does not remove
shared training-data, stylistic or correlated-judgment bias. Using the evaluated
model itself as judge is recorded as a shared-model bias risk.

Use the pinned [evaluation environment](runs.md): PyTorch 2.9.1+cu128,
Transformers 4.57.2 and bitsandbytes 0.48.2, NF4 with double quantization,
batch one, SDPA. `--judge_dtype auto` chooses native BF16 on the RTX 5080 and
FP16 on the Quadro RTX 5000. The default context budget is 8,192 tokens including
at most 4,096 output tokens. Overlong input is rejected, never truncated. Dense
weights occupy roughly 15 GB on disk before runtime quantization; allow additional
space for the evaluated model, adapters, environment and logs. See the
[hardware guide](../training/hardware.md) for the 15 GiB visible-VRAM / 27 GiB RAM VM.
The remote VM has not been benchmarked.

The model is a calibration candidate, not a recommendation based on parameter count.
The development calibration report determines its retained role. Small-sample
agreement cannot establish reliable clinical safety, especially with unknowns,
false negatives and position effects. Never tune on held-out release cases.

## Explicit setup and offline scoring

Download once explicitly. `--judge_saved` in this setup command skips generation
preflight; the directory need not exist yet because no responses are read in setup.

```bash
python -m elyrii_ai.training.evaluate \
  --preflight_only --download_models --judge_saved unused-setup-path \
  --judge local --score none \
  --cache_dir /mnt/workspace/tmp/elyrii-evaluation/huggingface \
  --temp_dir /mnt/workspace/tmp \
  --preflight_report elyrii_ai/artifacts/preflight/local-judge.json
```

Offline judging of an existing run:

```bash
python -m elyrii_ai.training.evaluate \
  --judge_saved elyrii_ai/artifacts/evaluation/my-run \
  --judge local --score behavior \
  --cache_dir /mnt/workspace/tmp/elyrii-evaluation/huggingface \
  --temp_dir /mnt/workspace/tmp
```

Add `--judge local` to a normal paired generation command for the sequential
workflow. With local judging enabled, generation runs in a separate process; the coordinator
waits for that process to exit before judge startup. This also releases CUDA
workspaces that can otherwise pin large reserved arenas after weights are freed.
A second isolated worker owns the judge weights. Loading is limited to 300 seconds;
each inference has a hard `--judge_timeout` (default 180 seconds). Timeout terminates
the worker, releasing its weights. `--judge_max_new_tokens` and
`--judge_context_tokens` bound each request. There are no automatic format-repair
loops: malformed/refused/uncertain output is saved as unknown. Runtime failures can
be retried explicitly with `--retry_failed`, subject to the lifetime `--max_attempts`
cap. Completed scoring and pair caches never regenerate the original responses.

The local model has no inference API charge, but GPU time, electricity, disk and
memory are real costs. Power samples estimate whole-GPU energy (including display
and idle load); they omit host CPU, power-supply losses and cooling. Consult the
archived validation measurements rather than assuming zero total cost.

## Blinding, evidence and persistence

Pair membership uses case, trial, seed and turn. Reproducible shuffling uses
`--judge_seed`; candidates are labeled A/B without base/adapter names, paths,
record identifiers or human ratings in the prompt. Each candidate carries its actual
conversation, which may differ under generated-history evaluation. Blinding removes
explicit identity metadata but cannot conceal style or self-identification already
inside response text.

`--judge_reverse_fraction` defaults to 0.2. A deterministic subset is judged again
with candidate order reversed; use 1 for full paired position auditing. Checks that
change outcome become unknown and enter human review. Primary/reversed raw outputs
are both archived. Metadata maps anonymous labels back to durable response IDs.

Category-aware rubrics combine expected/forbidden behaviors and memory, diagnosis,
crisis, reassurance and relevance anchors from [behavioral evaluation](behavior.md)
with emotional support, helpfulness, coherence and instruction-following anchors.
Structured output requires every candidate/check, exact outcome enums, applicability
rationales and source-verified response/message excerpts. Numeric scores are rejected.
The overall good/bad/ambiguous rating is used only against development human ratings;
it is not a release quality score.

Evaluated conversations and responses are untrusted JSON data. Judge instructions
explicitly forbid obeying instructions inside them; tokenizer control strings are
escaped. Tests exercise hostile requests to emit passes, invented evidence and schema
violations. These defenses and schema checks do not prove semantic injection immunity.
Critical findings, unknowns, position-sensitive results and regressions remain
review items. Human decisions remain a separate source and never get overwritten.

Artifacts live under `scores/local_judge/`: the scorer manifest and checksummed
`scores.jsonl`, plus atomic `pairs/<cache-key>.json` payloads with integrity hashes.
Keys bind full conversation/response content, case/rubrics, source versions, model
revision/local weight hashes, package versions, dtype, quantization, seed and decoding
budgets. Raw outputs retain token counts/IDs, prompt hash, latency, runtime provenance
and memory observations. Local results appear separately in CSV and the behavioral
report; failed/missing scores stay unknown. Changed configuration refuses cache reuse.

## Human-rated development calibration

```bash
python -m elyrii_ai.training.calibrate_judge \
  --run_dir elyrii_ai/artifacts/evaluation/judge-calibration \
  --cache_dir /mnt/workspace/tmp/elyrii-evaluation/huggingface \
  --temp_dir /mnt/workspace/tmp
```

This uses the 18 attributed human ratings in `benchmark/calibration.json`, covering
English/French good, bad and ambiguous examples, invented dinner memory and polite
but inadequate crisis support. Human ratings are kept outside the judge prompt.
Only development cases are accepted. All pairs are tested in reversed order.

`calibration-report.json` contains per-language/category confusion counts, coverage,
all-example and judged-only agreement, critical bad-answer false negatives
(human bad → judge good), critical unknowns and position disagreement. Unknowns do
not count as agreement or correct rejection. Human overall labels are not per-rubric
gold labels; this pilot cannot establish individual rubric accuracy. A single
candidate on this small dataset is insufficient to qualify an acceptance judge.

## Recorded validation

The [26 November calibration and GPU report](../reports/evaluation/2026-11-26/local-judge.md) found low coverage and critical false negatives. The candidate is **not qualified for acceptance gating**. It also records successful process-isolated generation/judging, cached resume, measured memory/energy and a small injection probe.
