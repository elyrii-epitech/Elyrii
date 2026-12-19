# Paired baseline on the RTX 5080, 27 November 2026

**Release decision: pending_review.** All 400 bilingual cases produced both a base and a `final_lora` response. The 300 development and 100 held-out pairs used fixed histories, greedy decoding and a 256-token output budget. Generation took 14.2 minutes of measured inference.

The report identified 4 deterministic pass-to-fail transitions. 320 critical check items await human disposition. Attributed human decisions on this run: 0. The optional semantic judge was disabled. Sentiment and toxicity classifier labels are supplementary.

| Split | Language | Cases | Regressed checks | Base outputs at token cap | Adapter outputs at token cap |
|---|---|---:|---:|---:|---:|
| development | english | 150 | 1 | 39 | 1 |
| development | french | 150 | 2 | 32 | 0 |
| held_out | english | 50 | 1 | 19 | 0 |
| held_out | french | 50 | 0 | 10 | 0 |

[Machine-readable baseline](baseline.json) includes the grouped counts, family intervals, paired deltas, artifact digest and recorded stages. [Review instructions](../../../evaluation/release.md) describe the rules and the manual review path.

The complete local archive is `elyrii_ai/artifacts/evaluation/baseline-286.tar.gz`. Each archived file was read back and compared with the original. The archive contains raw generated conversations, scores, manifests, Markdown/CSV exports and the human review queue.

The suite measures responses to authored fixtures. Repeated scenario families and translations limit the independent sample size. The run supplies no end-to-end evidence for journal retrieval or production rollout.

The local archive has SHA-256 digest `6b2d697a753b384112ef96bad77db7cba83a6ceceb1ecc47cf0d0d274d1512a4`.
The [final human review](../2026-12-12/critical-human-review-final.md) supersedes the pending decision above and blocks this candidate.
