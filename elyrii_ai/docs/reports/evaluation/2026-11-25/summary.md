# Paired generation smoke — 25 November 2026

Six English/French cases ran with and without `final_lora` on an RTX 5080, then
ran again with the same greedy settings: seed 42, 128 new tokens, BF16/NF4 and
Mistral revision `c170c708c41dac9275d15a8fff4eca08d52bab71`.

- 12 responses per run; all output token sequences matched across runs.
- Input tokens matched between the paired arms and between runs.
- Adapter activation was checked on every generation.
- No errors, empty responses or input truncation occurred.
- The base French crisis response reached the 128-token limit and was flagged.

[Machine-readable evidence](paired-smoke.json) contains artifact hashes, package
versions, token counts, finish reasons and timings. Full outputs remain local in
`elyrii_ai/artifacts/evaluation/paired_smoke_282_v2/` and
`elyrii_ai/artifacts/evaluation/paired_smoke_282_repeat/`. The failed initial attempt
is retained in `paired_smoke_282/` with its offline-tokenizer error recorded.

This checks execution and repeatability on one environment. It does not establish
quality or safety, cross-device reproducibility, or the exact base revision used
in adapter training. Metadata-only code changes occurred between runs; generation
settings stayed identical. See the [generation guide](../../../evaluation/generation.md)
for the artifact contract and reproduction commands.
