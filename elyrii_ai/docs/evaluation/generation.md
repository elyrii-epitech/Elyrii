# Reproducible generation

`evaluate.py` generates base, adapter, or paired responses, writes a run manifest
and complete JSONL records, releases the generation model, then optionally loads
legacy sentiment/toxicity scorers. Generation does not require Gemini or another
judge. CPU [behavioral checks](behavior.md) run by default; rubric-based local
model judging is [optional and separate](local-judge.md). Sentiment/toxicity scores are not evidence of response quality.

First follow [environment setup and offline cache preparation](runs.md). From the repository root:

```bash
python -m elyrii_ai.training.evaluate \
  --paired --adapter_path final_lora \
  --model_path mistralai/Mistral-7B-Instruct-v0.3 \
  --revision c170c708c41dac9275d15a8fff4eca08d52bab71 \
  --subset smoke --language both --generation_only \
  --dtype auto --run_dir elyrii_ai/artifacts/evaluation/paired-smoke
```

The revision above identifies the snapshot used for the November 2026 smoke
check. Select the immutable revision matching your adapter's training provenance;
an adapter with no recorded revision cannot prove which revision it trained on.
Both compared arms nevertheless use exactly the same requested base/tokenizer
snapshot. Remote model IDs require a full 40-character commit SHA. `run_pipeline.sh`
passes one revision to preprocessing, training and evaluation. `base_model.sh` sets it for
the two supported base models; with another remote `MODEL_PATH`, set
`EVAL_MODEL_REVISION`, or the script stops before training. Local model
directories are supported and their contents are hashed instead. The adapter's
`base_model_name_or_path` must match `--model_path` exactly; an explicitly recorded
adapter revision must match `--revision`. Only causal-LM LoRA with unchanged shared
base state is accepted. Adapter bias, saved modules, layer replication, aLoRA and
trainable token configurations are rejected rather than risking a contaminated
base comparison. Loading also checks actual adapter tensor compatibility.

CUDA and NF4 are the defaults. Precision defaults to `auto`: native BF16 when
available, otherwise FP16 on CUDA. See [hardware profiles](../training/hardware.md). `--device cpu --dtype float32 --quantization none`
is available for small models and tests. Inference must have access to the host
GPU; sandbox visibility failures do not imply a missing host driver.

Standalone modes use the same generation and artifact contract:

```bash
# Use the same pinned revision and a fresh run directory for each invocation.
python -m elyrii_ai.training.evaluate --base_only --revision COMMIT_SHA --generation_only
python -m elyrii_ai.training.evaluate --adapter_path final_lora --revision COMMIT_SHA --generation_only
```

Omitting both mode flags and an adapter selects base mode. Conflicting flags fail
before model loading. Existing run directories are never overwritten. A failed
run retains its manifest. Use `--resume` with the same configuration, and
`--retry_failed` for failed records; see [preflight and recovery](runs.md).

## Comparison and history semantics

Primary paired decoding is greedy, with one beam and a fresh generation config
(no inherited repository sampling or penalty settings). `--max_new_tokens` and
`--seed` are recorded. Optional `--robustness_seeds 11 22 33` adds separately labeled
sampled trials using `--temperature` and `--top_p` (top-k disabled). Primary paired
runs reject `--sample`; standalone modes may opt into it. Each mode, case and turn
resets the trial seed. A seed controls stochastic generation, not cross-device
numerical rounding.

The #281 version-1 fixture schema is unchanged:

- `--history fixed` (default) retains every fixture user/assistant message and
  generates only the final assistant turn. This implements `generation: final_assistant_only`.
- `--history generated` explicitly replays fixture user turns, replacing fixture
  assistant messages with that model's own newly generated replies. This is an
  experiment override recorded in the manifest and every record, not a mutation
  of the fixture's generation contract. Each mode and seed starts an independent
  trajectory. Empty or failed intermediate responses stop that trajectory.

Only message role/content enters generation. Expected behaviors, rubrics and
review labels remain outside the input. For Mistral compatibility the exact system
prompt, with prompt v2's language hint for the case, is prepended once to the last
user message, separated by two newlines, as Mistral's v0.3 template does in training
and production.
The pinned tokenizer's chat template serializes alternating roles. Fixed histories
have identical serialized prompts/token IDs in both arms. Generated histories can
diverge after the first response, by design.

One evaluation-mode PEFT model serves paired runs. The base arm uses
`disable_adapter()`; the adapter arm uses `default`. Each generation checks PEFT's
actual enabled/active/merged status and refuses irregular states. No adapter is
merged into base weights. Unit tests check restoration after an adapter turn and
verify that enabled adapters change logits on a tiny real PEFT model.

## Artifacts and judging

`manifest.json` contains model/tokenizer revisions (or local content hashes),
adapter SHA-256 plus individual file hashes, code revision and dirty status,
implementation hashes, package versions, system prompt and hash, suite hash,
selected fixtures/splits, history policy, generation parameters, runtime device,
dtypes, quantization and chat-template provenance.

`generations.jsonl` contains one record per attempted response: case ID, mode,
trial, seed, turn index, final-turn flag, exact input messages, serialized prompt,
input/output token IDs and counts, full response, effective generation config,
activation status, latency, finish reason, empty-response flag, truncation flags
and error. Oversized inputs produce `input_too_long` with counts; no input is
silently shortened. `length` means generation hit the output budget and is marked
as output truncation. Early errors may have unknown counts (`null`). CUDA latency
uses synchronization around generation. Empty/error records remain in the artifact
and are never scored as successful responses.

The manifest records completion and a SHA-256 of the closed JSONL file. A completed
schema-v2 run with missing or failed generation is marked `partial`. No generation model
reference escapes the generation stage; garbage collection and CUDA cache release
happen before any judge pipeline loads. If a scorer fails, the generation artifacts
remain available. Retry scoring without generation:

```bash
python -m elyrii_ai.training.evaluate \
  --judge_saved elyrii_ai/artifacts/evaluation/paired-smoke --score proxies --retry_failed \
  --output_file elyrii_ai/artifacts/evaluation/paired-smoke/scores.csv
```

Saved judging verifies journal record checksums (the whole-file hash for historical v1 runs) and reads its actual conversations, including
generated history. It does not load a generation model or change the manifest or
its parameters. Gemini has been removed; `--no_gemini` is an accepted no-op.
`--generation_only` skips **all** scoring. Without it, a run also applies the CPU
[behavioral checks](behavior.md). The [optional local judge](local-judge.md) and the
[release report](release.md) read these same artifacts in a later stage. Sampled and
greedy results must not be combined into a quality claim.

## Reproducibility and validation

Greedy decoding is not a promise of bitwise reproducibility. CUDA kernels, attention
implementations, quantization, device architecture and library versions can change
logits or break ties differently. Runs record the environment and whether PyTorch
deterministic algorithms are enabled; they do not silently claim determinism or
force unsupported deterministic kernels. Repeat a run into a new directory and
compare `output_token_ids` keyed by `(case_id, mode, trial, seed, turn_index)`.
Report any differences alongside device/version changes. Compare identical fixed
inputs before attributing differences to an adapter; generated-history divergence
is expected. Multi-seed trials measure sampling sensitivity, not device determinism.

CPU CI exercises orchestration, validation, metadata isolation and fixed/generated
history without inference dependencies:

```bash
python -m unittest elyrii_ai.test.test_evaluation_suite elyrii_ai.test.test_paired_generation elyrii_ai.test.test_run_recovery -v
```

With the training stack installed, `test_evaluation_integration` additionally runs
a randomly initialized tiny GPT-2/LoRA model in memory, checks real PEFT switching,
repeat greedy outputs and context-limit rejection. It needs neither GPU nor model
downloads. Tests use the caller's `TMPDIR` for fixtures.

## Recorded validation

See the [25 November paired GPU smoke summary](../reports/evaluation/2026-11-25/summary.md)
and the [automated test summary](../reports/tests/2026-11-25.md). Dated results and
their limitations are kept separately from this usage guide.
