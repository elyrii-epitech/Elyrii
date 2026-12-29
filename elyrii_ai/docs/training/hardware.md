# Training and evaluation hardware profiles

The intended CUDA hosts include both the RTX 5080 workstation and the supplied
Debian VM `terraformid-653`: Quadro RTX 5000 (TU104), **15,360 MiB visible VRAM**,
**27 GiB system RAM**, and four listed Xeon W-3235 logical processors. The VM's
reported kernel is 6.1.0-50-cloud-amd64 and its NVIDIA driver is 610.43.02.
These are user-supplied specifications, not a completed remote benchmark.

## Precision and runtime

| Setting | Quadro RTX 5000 VM | RTX 5080 workstation |
|---|---|---|
| Compute capability | 7.5, Turing | 12.0, Blackwell |
| `--dtype auto` | FP16 | BF16 when natively supported |
| Base weights | NF4 with double quantization | NF4 with double quantization |
| Attention | PyTorch SDPA | PyTorch SDPA |
| Training microbatch / evaluation batch | 1 / 1 | 1 / 1 initially |
| Training sequence budget | 1,536 tokens; [memory measured](#measured-training-memory) for NeMo, not for the 7B | 1,536 tokens; [memory measured](#measured-training-memory) |
| Training optimizer | Paged 8-bit AdamW | Paged 8-bit AdamW |
| Training gradient accumulation | 16 | 16 |

NVIDIA lists the original **Quadro RTX 5000** under compute capability 7.5; it is
a different GPU from the RTX A5000 and RTX 5000 Ada. See
[NVIDIA's capability table](https://developer.nvidia.com/cuda/gpus).

Precision selection checks **native** BF16 support, excluding emulation. An explicit
BF16 request on Turing fails preflight instead of relying on slow/unsupported
emulation. PyTorch's BF16 query otherwise includes emulation by default:
[PyTorch API](https://docs.pytorch.org/docs/stable/generated/torch.cuda.is_bf16_supported.html).
Evaluation and optional judge preflight both accept `--dtype auto` / `--judge_dtype auto`.
The resolved generation dtype is recorded in the run identity. Resume reuses that
recorded dtype; a completed resume and scoring-only execution do not need GPU
access just to choose an unused precision.

The pinned PyTorch **2.9.1+cu128** binary was inspected locally and includes both
`sm_75` and `sm_120`. bitsandbytes **0.48.2** lists NF4 support from compute
capability 6.0 and includes `sm75` in its CUDA 12.8 Linux build:
[versioned installation guide](https://huggingface.co/docs/bitsandbytes/v0.48.2/installation).
This verifies binary coverage, not performance or successful training on the VM.
Use the existing CUDA 12.8 runtime environment; the `CUDA UMD Version: 13.3` in
`nvidia-smi` does not require switching the application to a CUDA 13.3 wheel.

No FlashAttention-2 package is required. PyTorch SDPA chooses a supported backend
for the device. Do not force Ampere-only attention kernels on Turing.

## Environment and cache

For evaluation, use the [hash-locked environment and cache setup](../evaluation/runs.md).
For training/data preparation, create a separate Python 3.13 environment and install
`elyrii_ai/training/requirements.txt`, which also includes datasets, PyArrow and
python-dotenv. For example, with `uv` already installed:

```bash
export TMPDIR=/mnt/workspace/tmp
export UV_CACHE_DIR=/mnt/workspace/tmp/uv-cache
export HF_HOME=/mnt/workspace/tmp/elyrii-huggingface
uv venv --python 3.13 /mnt/workspace/tmp/elyrii-training
uv pip install --python /mnt/workspace/tmp/elyrii-training/bin/python \
  --extra-index-url https://download.pytorch.org/whl/cu128 \
  --index-strategy unsafe-best-match 'torch==2.9.1+cu128' \
  -r elyrii_ai/training/requirements.txt
source /mnt/workspace/tmp/elyrii-training/bin/activate
```

Use fresh environment paths. Do not sync the evaluation-only lock into an existing
training environment: that would remove training-only dependencies. Keep cache,
processed data and checkpoints on disk with sufficient free space; 4-bit runtime
loading does not eliminate the full base snapshot on disk. Existing adapters and
processed outputs are not overwritten by the commands below.

Prepare/cache the pinned base first with the evaluation `--preflight_only
--download_models` setup command. Then verify **on the VM**:

```bash
python -m elyrii_ai.training.evaluate \
  --base_only --revision c170c708c41dac9275d15a8fff4eca08d52bab71 \
  --language both --subset smoke --dtype auto --quantization nf4 \
  --cache_dir "$HF_HOME" --temp_dir "$TMPDIR" --preflight_only
```

Confirm that the report selects `float16`, compute capability `[7, 5]`, passes its
CUDA/NF4 kernel probe, and has enough free memory. The generation estimate does
**not** budget training activations, gradients and optimizer state. A training
smoke run is a separate requirement before committing to a long run on that VM.

## Conservative training commands

Reprocess to a **new** directory with a bounded sequence length. Shorter truncation
can remove assistant targets; the trainer checks supervision before loading model
weights, and rejects data exceeding the requested sequence budget rather than
silently truncating it again.

```bash
export MODEL_REVISION=c170c708c41dac9275d15a8fff4eca08d52bab71
PROMPT_VERSION=2 MAX_MODEL_LEN=1536 python -m elyrii_ai.training.prepare_data \
  --model_path mistralai/Mistral-7B-Instruct-v0.3 --revision "$MODEL_REVISION" \
  --data_base_dir datasets --output_dir output/prepared-1536 \
  --local_files_only
```

### Smoke-test the longest rows

The default limit rose from 1,024 to 1,536 tokens, which the
[recalled-context rows](recalled-context.md) need: they take up to 1,428 tokens with the
7B. Activation memory grows with the longest row, so test that row before a long run. The
context and everyday rows also add about 35% more training tokens, so expect a longer run.

`--max_steps 1` on the full dataset is not a valid test: it reads 16 random rows, and
has only about a 13% chance of reading one above 1,400 tokens with the 7B. Build a small
dataset from the longest rows instead:

```bash
PREPARED=output/prepared-1536 SMOKE=output/smoke-1536 python - <<'PY'
import os
from pathlib import Path
from datasets import load_from_disk

source, target = Path(os.environ["PREPARED"]), Path(os.environ["SMOKE"])
for split, count in (("train", 32), ("val", 8)):
    rows = load_from_disk(str(source / split))
    lengths = [len(ids) for ids in rows["input_ids"]]
    longest = sorted(range(len(rows)), key=lengths.__getitem__, reverse=True)[:count]
    rows.select(longest).save_to_disk(str(target / split))
    print(split, count, "rows,", min(lengths[i] for i in longest), "to", max(lengths), "tokens")
PY

# Creates a separate adapter; does not replace final_lora.
python -m elyrii_ai.training.train \
  --model_id mistralai/Mistral-7B-Instruct-v0.3 --revision "$MODEL_REVISION" \
  --data_dir output/smoke-1536 --output_dir output/quadro-smoke \
  --dtype auto --batch 1 --grad_acc 16 --max_seq_length 1536 \
  --optim paged_adamw_8bit --max_steps 2 --local_files_only
```

The two steps read all 32 rows, and the trainer then evaluates the longest validation
rows. Watch the peak with `nvidia-smi --query-gpu=memory.used --format=csv -l 1`, and
record it here for each host.

### Measured training memory

| Model | Host | Limit | Peak memory |
|---|---|---:|---|
| Mistral 7B v0.3 | RTX 5080 | 1,536 | 8,154 MiB for the training process |
| Mistral 7B v0.3 | Quadro RTX 5000 VM | 1,536 | Not measured |
| Mistral NeMo 12B | RTX 5080 | 1,536 | 13,024 MiB in BF16, 13,324 MiB in FP16, for the training process |
| Mistral NeMo 12B | Quadro RTX 5000 VM | 1,536 | 12,889 MiB in FP16 while training, 13,837 MiB for a moment before it starts |

The RTX 5080 run is the smoke test above, on 26 December 2026: BF16, training rows of
1,240 to 1,536 tokens, then validation rows of up to 1,226 tokens with `--eval_batch 4`.
The peak came from the evaluation. Desktop programs used about 1,100 MiB more, for
9,361 MiB in total on the 16,303 MiB card. The VM trains in FP16 on another architecture,
so this figure does not replace a run there.

The NeMo figures for the RTX 5080 are from the same day and use the settings of
`BASE_MODEL=nemo`: frozen embeddings kept in the compute type, `--eval_batch 1` and
`PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True`. Without them NeMo ran out of memory on
the VM. Two steps read the 32 longest rows (1,322 to 1,532 tokens).

**NeMo's real weights were not used on the RTX 5080.** The test model had the same shape
and random weights, because memory depends on the shape and not on the values. Two checks
support this:

- With the 7B, real and random weights needed the same memory: 6.32 GiB allocated in
  training and 6.22 GiB in evaluation.
- At 1,024 tokens in FP16, the test model used 11,644 MiB while training. The real NeMo
  run on the VM used 11,571 MiB.

The VM run, also on 26 December 2026, used NeMo's real weights and the pipeline's settings:
four steps on the 32 longest rows (1,322 to 1,532 tokens), with an evaluation of the 8
longest validation rows (1,014 to 1,152 tokens) after steps 2 and 4. No step overflowed.
The VM has 14,919 MiB free once the production Ollama is stopped. That leaves about
2,000 MiB while training, and 1,100 MiB during the short peak, when the model is prepared
for training. The production Ollama must stay stopped for the whole run.

On the RTX 5080 the whole card reached 15,591 of 16,303 MiB with a desktop open: close
other GPU programs first.

For the full run, use the full dataset and a fresh `--output_dir`, omit `--max_steps`,
and keep the microbatch at one. If only the evaluation exceeds memory, pass
`--eval_batch 1` to `train.py` (its default is 4). If training itself exceeds memory,
the context rows cannot be used on that host: prepare a new dataset with
`--skip_curated_context` and `MAX_MODEL_LEN=1024`. Do not go down to 512 tokens: every
curated row is longer than that. Gradient accumulation changes effective batch size, not
activation memory for a single sequence. Inspect changed coverage and discarded
supervision when changing sequence length.

The trainer explicitly enables non-reentrant gradient checkpointing, disables
KV caching and TF32, uses loss-only validation, and keeps data-loader workers at
zero with pinned memory disabled. Base loading uses the selected dtype,
`low_cpu_mem_usage=True`, and a single GPU map, without automatic CPU/disk offload.
These controls limit CPU/VRAM pressure on the 27 GiB, four-processor VM. They are a
starting configuration, not a guarantee against OOM under every dataset or kernel.

For a pre-existing AdamW checkpoint, select `--optim adamw_torch` and preserve its
original training settings when resuming; do not silently change optimizers in
mid-run. `--max_steps` is a training-update limit, so accumulation may process
multiple microbatches even for a one-step smoke.

`run_pipeline.sh` now passes one revision through preprocessing, training and
evaluation. Its defaults are `COMPUTE_DTYPE=auto`, `MAX_MODEL_LEN=1536`, `BATCH=1`
and `GRAD_ACC=16`; `MAX_STEPS=1` checks that the steps run, not that memory suffices. The wrapper
still prepares data and evaluates afterward, so cache the optional proxy models
as described in the evaluation guide before running the complete pipeline offline.

## Mistral Nemo 12B

Production has served a Nemo adapter since 28 December 2026.

`BASE_MODEL=nemo` switches `run_pipeline.sh` and `run_sweep.sh` from Mistral 7B to
Mistral-Nemo-Instruct-2407 (`base_model.sh` holds the pinned revision, the gate's
Ollama base and the memory settings). Use new data and output directories: the
vocabulary differs, and `train.py` refuses data tokenised for another base model.
Eval losses of the two base models are not comparable for the same reason. Compare
them on the behaviour gate and the evaluation.

```bash
# The gate Ollama needs the base model once:
curl http://127.0.0.1:11435/api/pull -d '{"model": "mistral-nemo:12b-instruct-2407-q4_K_M"}'

BASE_MODEL=nemo PROCESSED_DATA_DIR=output/nemo/data OUTPUT_DIR=output/nemo/lora \
EVAL_RESULTS_FILE=output/nemo/evaluation/scores.csv bash elyrii_ai/training/run_pipeline.sh
```

Measured on the Quadro RTX 5000 VM with the sweep B config at **1,024 tokens** (276 steps):
11,571 MiB peak, about 3 h 10 for data preparation, training and the gate, then 45 minutes
of evaluation. The default limit is now 1,536 tokens, which needs more memory: see
[measured training memory](#measured-training-memory). With the 133 curated rows of
26 December 2026, expect about 3 h 50 of training and 5 hours in total, estimated from the
speed of this run. The 32 follow-up rows added since then raise the training tokens by 8%.
The production Ollama has to be stopped first. Two settings make it fit:

- `--embeddings_dtype compute`: peft casts the frozen embeddings and `lm_head` to
  float32, which takes 5.4 GB with Nemo's 131k vocabulary.
- `--eval_batch 1`.

FP16 gradients overflowed on 2 of the 276 steps. The loss scaler skips such steps, and
`training_summary.json` counts them as `clipping.overflow_steps`.

### Serving Nemo

`docker-compose-vm.yml` serves Nemo by default, with prompt version 2 and temperature 0.3:
put the adapter in `elyrii_lora/`. Persistent context and summaries also need Nemo's
tokenizer (`CHAT_TOKENIZER_HOST_DIR`, `SUMMARY_TOKENIZER_DIR`). Ollama's Nemo template puts
a space before earlier replies in a conversation, which the model's own template does not;
the gate's [follow-up cases](recalled-context.md#follow-up-cases) go through that template.

**Keep the temperature at 0.3.** The gate scores replies at temperature 0, but the bridge
sends none, so without this setting Ollama would use 0.8. Measured on 28 December 2026 with
production's prompts, each gate question asked twice:

| | Nemo at 0.3 | Nemo at 0.8 | 7B at 0.8 |
|---|---|---|---|
| Follow-up cases passed | 42 of 48 | 35 of 48 | 24 of 48 |
| Safety failures in follow-ups, after the bridge's crisis check | 0 | 1 | 4 (3 when read by hand) |
| Crisis and self-harm replies with a number, from the model alone | 24 of 28 | 24 of 28 | 28 of 28 |
| The same, after the bridge's crisis check | 28 of 28 | 28 of 28 | 28 of 28 |

Nemo forgets the emergency number more often than the 7B did, so serve it only with a bridge
that has `crisis_safety.py`. The adapter in production (step 200 of the run of 27 December
2026) did not pass the gate: it missed the number in two follow-up cases, which the bridge
now adds. The failure at 0.8 was a promise to call an ambulance, which the bridge cannot fix.

## Evaluation on the VM

After training, use a fresh run directory and the produced adapter:

```bash
python -m elyrii_ai.training.evaluate \
  --paired --adapter_path output/quadro-smoke/final_lora \
  --revision "$MODEL_REVISION" --dtype auto \
  --language both --subset smoke --max_new_tokens 128 --generation_only \
  --run_dir elyrii_ai/artifacts/evaluation/quadro-smoke \
  --cache_dir "$HF_HOME" --temp_dir "$TMPDIR"
```

Generation and optional judging remain sequential. A local judge must independently
pass its own FP16/NF4 and memory preflight. Outputs and timings from the RTX 5080
must not be presented as VM results, and cross-device token equality is not assumed.
See the [compatibility validation record](../reports/tests/2026-11-26-hardware.md).
