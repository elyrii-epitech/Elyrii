# Evaluation recovery validation — 25 November 2026

Issue #283 was exercised in a **fresh environment installed from the hash-locked
evaluation requirements**, without the Gemini distribution installed. The run used
the cached pinned Mistral base, local `final_lora`, RTX 5080, BF16/NF4, greedy seed
42, the six bilingual smoke cases and a 128-token output limit.

## Observed GPU experiment

1. Generation was interrupted with SIGINT after one response committed. The CLI
   returned 130 and the generation manifest retained partial status.
2. The same command resumed with `--resume`. The original journal prefix was
   unchanged, and the run completed with **12 unique response records**.
3. A separate `--judge_saved --score proxies` process completed **12 sentiment and
   12 toxicity proxy records**. Generation manifest and journal bytes were unchanged.
4. Reports showed completed requested stages with quality/safety **unassessed**.

The cache, tokenizer, adapter and CUDA/NF4 kernels passed preflight. Memory checks
use an estimate, not an OOM guarantee. See [machine-readable evidence](resume.json)
for observed memory, environment versions, lock/source hashes and record counts.
Full local evidence lives in `elyrii_ai/artifacts/evaluation/resume-283/`; command
logs are under `elyrii_ai/artifacts/tests/2026-11-25/resume-*.log`.

The GPU experiment's implementation hashes are preserved in the evidence. Final
validation/error-status refinements were subsequently exercised by the
[focused regression suite](../../tests/2026-11-25-resume.md); they did not regenerate
or rewrite the recorded GPU responses.

## Scope and limitations

This validates persistence, interruption recovery and independent local scoring,
not model quality, safety, cross-device determinism or rubric calibration. Optional
local rubric-judge readiness is preflighted separately; rubric execution is #285.
Judge OOM, unavailable cache, failure and scoring-only retry are covered by
controlled tests, with semantic outcomes remaining pending/failed rather than
passing or falling back to a paid API. Historical schema-v1 artifacts remain
readable for scoring but require a new schema-v2 run for generation resume.

See [setup and recovery](../../../evaluation/runs.md) for reproducible commands,
retry limits and the artifact contract.
