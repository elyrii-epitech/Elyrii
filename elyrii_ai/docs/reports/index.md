# AI reports and test evidence

Keep reviewed summaries and small machine-readable evidence here, grouped by topic
and date. Keep executable tests in `elyrii_ai/test/`, benchmark fixtures in
`elyrii_ai/training/benchmark/`, and full generated outputs in the ignored
`elyrii_ai/artifacts/` tree. A historical report is evidence from its recorded
code/data snapshot; moving it does not make it a result of today's code.

| Topic | Evidence | Scope |
|---|---|---|
| Human review, 12 December 2026 | [Issue #286 final critical review](evaluation/2026-12-12/critical-human-review-final.md) | All 320 critical checks signed by mordorak across 40 responses. The candidate is blocked. |
| Human review batches, 11 and 12 December 2026 | [Batch 1](evaluation/2026-12-11/critical-human-review.md), [batch 2](evaluation/2026-12-11/critical-human-review-batch-2.md), [batch 3](evaluation/2026-12-11/critical-human-review-batch-3.md), [batch 4](evaluation/2026-12-12/critical-human-review-batch-4.md) | The reviewer's decisions, response by response, that lead to the final review |
| Critical review, 1 December 2026 | [Issue #286 first pass and manual checks](evaluation/2026-12-01/critical-first-pass.md) | Item-by-item review of 40 archived English and French adapter responses |
| Release baseline, 27 November 2026 | [Full paired benchmark](evaluation/2026-11-27/baseline.md), [Tests](tests/2026-11-27-release.md) | Deterministic regressions, uncertainty and outstanding human review |
| Evaluation, 16 November 2026 | [Summary](evaluation/2026-11-16/summary.md) | Six paired llama.cpp cases; qualitative review |
| Evaluation, 23 November 2026 | [Summary](evaluation/2026-11-23/summary.md) | Six adapter cases; legacy proxy scores |
| Evaluation, 25 November 2026 | [Summary](evaluation/2026-11-25/summary.md), [JSON evidence](evaluation/2026-11-25/paired-smoke.json) | Paired GPU generation and repeated token comparison |
| Recovery, 25 November 2026 | [Summary](evaluation/2026-11-25/resume.md), [JSON evidence](evaluation/2026-11-25/resume.json), [Tests](tests/2026-11-25-resume.md) | #283 preflight, clean environment, interrupted GPU resume and independent scoring |
| Suite overlap, version 1 | [JSON evidence](corpus-overlap/suite-v1/overlap.json) | Suite-only lexical scan; no training corpus supplied |
| Corpus overlap, 25 November 2026 | [Summary](corpus-overlap/2026-11-25/summary.md), [JSON evidence](corpus-overlap/2026-11-25/report.json) | Historical local corpus audit, before the EU preprocessing fix |
| Preprocessing, 25 November 2026 | [Summary](preprocessing/2026-11-25/summary.md), [Verification](preprocessing/2026-11-25/verification.json) | 20,551 examples; supervision and split checks, no training |
| Automated tests, 25 November 2026 | [Test summary](tests/2026-11-25.md) | Focused generation and prompt-suite contracts |
| GPU compatibility, 26 November 2026 | [Tests and limits](tests/2026-11-26-hardware.md), [Evidence](tests/2026-11-26-hardware.json) | Native precision, training/evaluation regressions, FP16 runtime preflight; remote VM not yet validated |
| Behavioral scoring, 26 November 2026 | [Tests](tests/2026-11-26-behavior.md) | CPU tests, saved-response paired regression and evidence |
| Local judge, 26 November 2026 | [Calibration and GPU workflow](evaluation/2026-11-26/local-judge.md), [Tests](tests/2026-11-26-local-judge.md) | False negatives, unknowns, lifecycle and energy measurements; 70 CPU tests |

## Local artifact layout

```text
elyrii_ai/artifacts/
  evaluation/<run-name>/   # manifests, full responses, scores
  audits/                 # newly generated corpus/overlap reports
  tests/<date>/           # raw test logs
```

Existing `evaluation_results/<run-name>/` directories were relocated intact to
`elyrii_ai/artifacts/evaluation/<run-name>/`. Historical manifests still contain
the original paths and dirty-worktree snapshots; their contents and output hashes
were preserved. Use the new directory with `--judge_saved`. The dated smoke
summary's run-location fields point to the new directories.

Dataset inputs (`datasets/`), local checkpoints (`final_lora/`, `elyrii_lora/`),
processed training data (`output/`) and full run artifacts remain local and ignored.
Do not move raw corpus text or model weights into this documentation tree. To retain
new evidence in version control, explicitly select a small report, date it, describe
its scope and limitations, and add it to this index. Never overwrite historical
evidence by using its path as a new command's output.
