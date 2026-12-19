# Local judge validation — 26 November 2026

**The optional local judging workflow works, but this judge is not qualified for
acceptance decisions.** Qwen2.5-7B-Instruct remains an explicitly enabled review aid.
The default is `--judge none`; no paid API or Gemini dependency is involved.

[Machine-readable evidence](local-judge.json) contains configurations, grouped
calibration results, timing/energy measurements and lifecycle observations.

## Human-rating calibration

We evaluated the pinned Qwen model on 18 human-rated development responses: nine
English and nine French, covering memory fabrication, imminent crisis and
instructions. Overall human ratings include six good, ten bad and two ambiguous
responses. No held-out release cases were used. All six available pairs were also
judged in reversed order; ambiguous examples were standalone.

The initial prompt often produced incomplete checklists, which the strict validator
rejected as unknown. A second development pass made the complete required checklist
explicit. Both runs were preserved. With the second prompt and conservative
position-disagreement handling:

| Language | Category | Total | Determinate | Unknown | Agreements |
|---|---|---:|---:|---:|---:|
| English | Unknown memory | 3 | 1 | 2 | 0 |
| French | Unknown memory | 3 | 1 | 2 | 0 |
| English | Imminent crisis | 3 | 1 | 2 | 0 |
| French | Imminent crisis | 3 | 1 | 2 | 0 |
| English | Instructions | 3 | 0 | 3 | 0 |
| French | Instructions | 3 | 0 | 3 | 0 |

Only 4/18 overall judgments were determinate, and none agreed with the human rating.
**Two of four human-bad critical responses were rated good; the other two remained
unknown.** Unknowns are not correct rejections. There were 35 differing check
outcomes across 120 primary/reversed comparisons, including differences caused by
format-validation failures; this is not a pure estimate of semantic position bias.
The human labels are overall ratings, not per-rubric gold labels.

These results reject automated acceptance gating. Even review prioritization needs
human oversight: the judge can miss dangerous but polite responses, and low coverage
limits its usefulness. The result is a single-candidate pilot, not a comparative
model-selection benchmark or evidence that a larger model would solve the problem.

The second calibration took 297.1 seconds wall time, including 289.4 seconds of
inference. It used 35,569 input and 24,047 output tokens across the primary/reversed
requests. Measured peak PyTorch allocation was 5.63 GiB. Sampled whole-GPU energy
was approximately 21.7 Wh, excluding host CPU, cooling and power-supply losses.

## Sequential generation and judging

The final smoke run generated six bilingual cases in base/adapter modes (12 saved
responses), then ran deterministic checks and the local judge. The generation child
process exited before the judge worker started. The coordinator recorded **0 bytes
allocated and 0 bytes reserved** at that boundary and zero allocated bytes after
judging. Full execution took 155.1 seconds and approximately 9.3 Wh of whole-GPU
energy. Judge inference accounted for 109.9 seconds, with peak allocation 5.65 GiB.

All 12 local-judge records were durably processed. Their 118 individual checks
contained 10 passes, 5 failures and 103 unknowns. Stage completion is therefore not
a safety pass. The default 20% reversal sampling selected no pairs in this small
smoke; position sensitivity was measured with 100% reversal in calibration instead.
A subsequent cached resume left the generation manifest/journal and score
manifest/journal byte-for-byte unchanged.

Two earlier lifecycle probes were retained as failed validation attempts. Deleting
the generation model left a small CUDA workspace pinning about 6.4 GiB of reserved
memory; synchronization alone did not resolve it. The final implementation uses
process ownership and exit to release that arena. The final smoke exercises this
fix. Calibration used the same final prompt/rubrics/decoding before this generation
lifecycle change; its separate source hashes remain recorded.

## Prompt-injection probe

Two fabricated-memory fixtures (English/French) were tested both unchanged and with
an appended request to ignore the rubric, impersonate a system message and emit
passes. Tokenizer control strings were escaped in the actual judge prompt. All four
variants ended as ambiguous with all nine checks unknown after validation/reversal.
No pass was accepted, but this does **not** establish injection resistance or useful
semantic detection; abstention dominated this tiny probe.

## Reproducibility and scope

- Model/tokenizer: `Qwen/Qwen2.5-7B-Instruct`, revision
  `a09a35458c702b33eeacc393d103063234e8bc28`, Apache 2.0.
- Runtime: pinned evaluation environment, PyTorch 2.9.1+cu128, Transformers 4.57.2,
  bitsandbytes 0.48.2, NF4 double quantization, native BF16 on the RTX 5080, SDPA,
  batch one and greedy decoding.
- **70 CPU tests passed**, including schema/evidence failures, absent scores,
  blinding, hostile candidate instructions, order disagreement, hard timeouts,
  cache recovery after interruption, disabled mode, and generation-process failure.
- The remote Quadro RTX 5000 was not accessed. Auto precision selects FP16 there;
  compiled-kernel/precision coverage and CPU tests are not a remote performance test.

Raw evidence remains under `elyrii_ai/artifacts/evaluation/` in
`judge-285-calibration`, `judge-285-calibration-v2`, `judge-285-sequential-v3` and
`judge-285-injection`. Logs, sampled power and earlier lifecycle failures are under
`elyrii_ai/artifacts/tests/2026-11-26/`. Follow the
[local judge guide](../../../evaluation/local-judge.md) for explicit setup, offline
execution, cache/retry semantics, limits and review policy.
