#!/bin/bash
# Elyrii Full Training Pipeline
# This script runs the data preparation, training, behaviour gate and evaluation
# steps in sequence.
#
# The behaviour gate serves every checkpoint on a separate Ollama (never the
# production one), with the base model pulled:
#   docker run -d --name elyrii-gate-ollama --device nvidia.com/gpu=all \
#       -p 127.0.0.1:11435:11434 -v elyrii_gate_ollama:/root/.ollama ollama/ollama
#   curl http://127.0.0.1:11435/api/pull -d '{"model": "mistral:7b-instruct-v0.3-q4_K_M"}'
# BASE_MODEL=nemo trains Mistral Nemo 12B instead of Mistral 7B, and gates it on
# mistral-nemo:12b-instruct-2407-q4_K_M (see base_model.sh). At 1,536 tokens it needs
# about 13 GiB of free GPU memory, so stop the production Ollama on a 15 GiB GPU.
# Set GATE_OLLAMA_URL to use another server, or SKIP_GATE=1 to leave it out.
# The gate picks the best checkpoint that passes; it is copied (adapter and
# tokenizer files, no optimizer state) to $OUTPUT_DIR/gated_lora, which is then
# evaluated and is the adapter to deploy. final_lora stays the best-eval-loss
# checkpoint and may have failed the gate. When no checkpoint passes, the
# pipeline stops after the gate with exit 1 and skips the evaluation.
#
# Every run needs its own OUTPUT_DIR (and PROCESSED_DATA_DIR): the gate serves
# every checkpoint it finds there, so old ones must not be mixed in.

set -e # Exit immediately if a command exits with a non-zero status

# Add the current directory to PYTHONPATH so that 'elyrii_ai' can be imported
export PYTHONPATH="$(pwd):$PYTHONPATH"

# Default configuration.
#
# Override these on the VM when needed, for example:
#   MODEL_PATH=/mnt/models/mistral_7B_instruct_v0.3 bash elyrii_ai/training/run_pipeline.sh
# If MODEL_PATH is a Hugging Face ID, export HF_TOKEN first for gated models.
source "$(dirname "${BASH_SOURCE[0]}")/base_model.sh"
# Evaluation now requires an immutable remote snapshot. Fail before training if
# that provenance is missing; local model directories are content-hashed instead.
if [[ ! -d "$MODEL_PATH" && ! "$EVAL_MODEL_REVISION" =~ ^[0-9a-f]{40}$ ]]; then
    echo "Set EVAL_MODEL_REVISION to the full base-model commit SHA used for training."
    exit 1
fi
DATA_BASE_DIR="${DATA_BASE_DIR:-./datasets}"
PROCESSED_DATA_DIR="${PROCESSED_DATA_DIR:-./data}"
OUTPUT_DIR="${OUTPUT_DIR:-./output}"
EVAL_RESULTS_FILE="${EVAL_RESULTS_FILE:-./elyrii_ai/artifacts/evaluation/pipeline/scores.csv}"
# Benchmark languages for the evaluation: english, french or both (150
# development cases each; both takes about twice as long).
EVAL_LANGUAGE="${EVAL_LANGUAGE:-both}"
SKIP_GATE="${SKIP_GATE:-0}"
GATE_OLLAMA_URL="${GATE_OLLAMA_URL:-http://127.0.0.1:11435}"
GATE_RESULTS_FILE="${GATE_RESULTS_FILE:-$OUTPUT_DIR/gate/gate_results.csv}"
GATED_ADAPTER="$OUTPUT_DIR/gated_lora"
# Prompt the adapter is prepared, trained and evaluated with (v2 adds the
# per-message language hint). Production must switch PROMPT_VERSION together
# with the adapter.
export PROMPT_VERSION="${PROMPT_VERSION:-2}"
EPOCHS="${EPOCHS:-1}"
# Sweep config B (selected): r=16, alpha 16 (standard scale 1.0), lr 5e-5,
# all-linear. On the same data it beat config A (lr 2e-5) on the behaviour
# gate: crisis resources 86% vs 36%. See run_sweep.sh for configs A, B and C.
LR="${LR:-5e-5}"
LORA_R="${LORA_R:-16}"
LORA_ALPHA="${LORA_ALPHA:-16}"
LORA_DROPOUT="${LORA_DROPOUT:-0.10}"
TARGET_PRESET="${TARGET_PRESET:-all-linear}"
BATCH="${BATCH:-1}"
GRAD_ACC="${GRAD_ACC:-16}"
MAX_GRAD_NORM="${MAX_GRAD_NORM:-1.0}"
# Eval (and checkpoint) every 200 steps on val_eval; stop after 2 evals without
# improvement. All checkpoints are kept for the behaviour gate.
EVAL_STEPS="${EVAL_STEPS:-200}"
EARLY_STOPPING_PATIENCE="${EARLY_STOPPING_PATIENCE:-2}"
COMPUTE_DTYPE="${COMPUTE_DTYPE:-auto}"
# The curated context rows take up to 1,428 tokens; prepare_data.py stops if one
# does not fit. GPU memory at this length is measured only on the 16 GiB Blackwell
# host. On the 15 GiB Turing host, run the longest-row smoke test in
# docs/training/hardware.md first. MAX_STEPS=1 is not enough, it rarely reads a long row.
export MAX_MODEL_LEN="${MAX_MODEL_LEN:-1536}"
# Set to 1 to train the comparison adapter, without the curated context rows.
SKIP_CURATED_CONTEXT="${SKIP_CURATED_CONTEXT:-0}"
MAX_STEPS="${MAX_STEPS:--1}"

echo "========================================"
echo "🚀 Starting Elyrii Training Pipeline"
echo "========================================"
echo "Model Path: $MODEL_PATH @ ${EVAL_MODEL_REVISION:-local}"
echo "Raw Datasets: $DATA_BASE_DIR"
echo "Processed Data: $PROCESSED_DATA_DIR"
echo "Output Directory: $OUTPUT_DIR"
echo "Prompt version: v$PROMPT_VERSION"
echo "Sequence limit: $MAX_MODEL_LEN tokens"
echo "Curated context rows: $([ "$SKIP_CURATED_CONTEXT" = "1" ] && echo "left out (comparison run)" || echo "included once reviewed")"
echo "Evaluation languages: $EVAL_LANGUAGE"
echo "Training config: sweep B (lr $LR, r $LORA_R, alpha $LORA_ALPHA, $TARGET_PRESET)"
if [ "$SKIP_GATE" = "1" ]; then
    echo "Behaviour gate: skipped (SKIP_GATE=1)"
else
    echo "Behaviour gate: $GATE_OLLAMA_URL, base $GATE_BASE_MODEL"
fi
echo "========================================"

# The gate would also serve, and could select, checkpoints of an earlier run.
if compgen -G "$OUTPUT_DIR/checkpoint-*" > /dev/null || [ -e "$OUTPUT_DIR/final_lora" ] || [ -e "$GATED_ADAPTER" ]; then
    echo "❌ Error: $OUTPUT_DIR already holds checkpoints or an adapter from an earlier run."
    echo "   Set OUTPUT_DIR to a new directory, or move the old run away."
    exit 1
fi

# Check the gate's Ollama before hours of training, not after.
if [ "$SKIP_GATE" != "1" ]; then
    if ! GATE_TAGS="$(curl -sf --max-time 10 "$GATE_OLLAMA_URL/api/tags")"; then
        echo "❌ Error: no Ollama answers at $GATE_OLLAMA_URL for the behaviour gate."
        echo "   Start a separate gate Ollama (see the top of this script), or set SKIP_GATE=1."
        exit 1
    fi
    if ! GATE_TAGS="$GATE_TAGS" python - "$GATE_BASE_MODEL" <<'PY'
import json, os, sys
names = [m.get("name", "") for m in json.loads(os.environ["GATE_TAGS"]).get("models", [])]
if any(n.startswith("elyrii-lora") for n in names):
    sys.exit("serves elyrii-lora, so it looks like the production Ollama; use a separate one")
if sys.argv[1] not in names:
    sys.exit(f"does not have {sys.argv[1]}; pull it first")
PY
    then
        echo "❌ Error: the gate Ollama at $GATE_OLLAMA_URL is not usable (see above)."
        exit 1
    fi
fi

# Step 1: Data Preparation
echo ""
echo "==== [1/4] Data Preparation ===="
if [ ! -d "$DATA_BASE_DIR" ]; then
    echo "❌ Error: Raw datasets directory '$DATA_BASE_DIR' not found."
    exit 1
fi

PREPARE_ARGS=()
if [ "$SKIP_CURATED_CONTEXT" = "1" ]; then
    PREPARE_ARGS+=(--skip_curated_context)
fi
python elyrii_ai/training/prepare_data.py \
    "${PREPARE_ARGS[@]}" \
    --model_path "$MODEL_PATH" \
    --revision "$EVAL_MODEL_REVISION" \
    --data_base_dir "$DATA_BASE_DIR" \
    --output_dir "$PROCESSED_DATA_DIR"

if [ ! -d "$PROCESSED_DATA_DIR/train" ]; then
    echo "❌ Error: Data preparation failed to produce training data in $PROCESSED_DATA_DIR/train"
    exit 1
fi
echo "✅ Data preparation successful!"


# Step 2: Model Training
echo ""
echo "==== [2/4] Model Training ===="
# Force setuptools to use the standard library's distutils to avoid Conda/Torch conflicts
export SETUPTOOLS_USE_DISTUTILS=stdlib

python elyrii_ai/training/train.py \
    --data_dir "$PROCESSED_DATA_DIR" \
    --output_dir "$OUTPUT_DIR" \
    --model_id "$MODEL_PATH" \
    --revision "$EVAL_MODEL_REVISION" \
    --dtype "$COMPUTE_DTYPE" \
    --max_seq_length "$MAX_MODEL_LEN" \
    --max_steps "$MAX_STEPS" \
    --epochs "$EPOCHS" \
    --lr "$LR" \
    --lora_r "$LORA_R" \
    --lora_alpha "$LORA_ALPHA" \
    --lora_dropout "$LORA_DROPOUT" \
    --target_preset "$TARGET_PRESET" \
    --batch "$BATCH" \
    --grad_acc "$GRAD_ACC" \
    --max_grad_norm "$MAX_GRAD_NORM" \
    --eval_steps "$EVAL_STEPS" \
    --eval_batch "$EVAL_BATCH" \
    --embeddings_dtype "$EMBEDDINGS_DTYPE" \
    --early_stopping_patience "$EARLY_STOPPING_PATIENCE"

ADAPTER_PATH="$OUTPUT_DIR/final_lora"
if [ ! -d "$ADAPTER_PATH" ]; then
    echo "❌ Error: Training failed to produce LoRA adapter in $ADAPTER_PATH"
    exit 1
fi
echo "✅ Model training successful!"


# Step 3: Behaviour Gate
echo ""
echo "==== [3/4] Behaviour Gate ===="
if [ "$SKIP_GATE" = "1" ]; then
    echo "⏭️  SKIP_GATE=1: not gating, so the evaluation uses final_lora. Gate it later with:"
    echo "   PROMPT_VERSION=$PROMPT_VERSION python -m elyrii_ai.training.ollama_gate --runs $OUTPUT_DIR --ollama_url $GATE_OLLAMA_URL --ollama_base $GATE_BASE_MODEL --output_file $GATE_RESULTS_FILE"
    EVAL_ADAPTER="$ADAPTER_PATH"
else
    echo "Serving every checkpoint in $OUTPUT_DIR on $GATE_OLLAMA_URL, next to the base model."
    python -m elyrii_ai.training.ollama_gate \
        --runs "$OUTPUT_DIR" \
        --ollama_url "$GATE_OLLAMA_URL" \
        --ollama_base "$GATE_BASE_MODEL" \
        --output_file "$GATE_RESULTS_FILE"

    GATE_SUMMARY="${GATE_RESULTS_FILE%.*}.json"
    if [ ! -f "$GATE_SUMMARY" ]; then
        echo "❌ Error: the behaviour gate did not write '$GATE_SUMMARY'"
        exit 1
    fi
    SELECTED_ADAPTER="$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))["selected_adapter"] or "")' "$GATE_SUMMARY")"
    if [ -z "$SELECTED_ADAPTER" ]; then
        echo ""
        echo "❌ No checkpoint passed the behaviour gate. Do not deploy any adapter from this run."
        echo "🚦 Gate report: ${GATE_RESULTS_FILE%.*}.md"
        echo "⏭️  Evaluation skipped. To evaluate a checkpoint anyway:"
        echo "   PROMPT_VERSION=$PROMPT_VERSION python -m elyrii_ai.training.evaluate --adapter_path $OUTPUT_DIR/checkpoint-N --model_path $MODEL_PATH --revision $EVAL_MODEL_REVISION --language $EVAL_LANGUAGE --score proxies --output_file $EVAL_RESULTS_FILE"
        exit 1
    fi
    if [ ! -f "$SELECTED_ADAPTER/adapter_model.safetensors" ]; then
        echo "❌ Error: the gate selected '$SELECTED_ADAPTER', which has no adapter_model.safetensors"
        exit 1
    fi

    # Copy the selected checkpoint without its optimizer state to a fixed path,
    # so deployment and evaluation never pick up final_lora by mistake.
    rm -rf "$GATED_ADAPTER"
    mkdir -p "$GATED_ADAPTER"
    for f in "$SELECTED_ADAPTER"/*; do
        case "$(basename "$f")" in
            optimizer.pt|scheduler.pt|scaler.pt|rng_state*.pth) ;;
            *) cp -r "$f" "$GATED_ADAPTER/" ;;
        esac
    done
    echo "$SELECTED_ADAPTER" > "$GATED_ADAPTER/GATED_FROM"
    echo "✅ $SELECTED_ADAPTER passed the gate; copied to $GATED_ADAPTER"
    EVAL_ADAPTER="$GATED_ADAPTER"
fi


# Step 4: Evaluation
echo ""
echo "==== [4/4] Model Evaluation ===="
echo "Evaluating $EVAL_ADAPTER ($EVAL_LANGUAGE)"
echo "Evaluation uses local CPU proxies after durable generation; no API judge."
python -m elyrii_ai.training.evaluate \
    --adapter_path "$EVAL_ADAPTER" \
    --model_path "$MODEL_PATH" \
    --revision "$EVAL_MODEL_REVISION" \
    --dtype "$COMPUTE_DTYPE" \
    --language "$EVAL_LANGUAGE" \
    --score proxies \
    --output_file "$EVAL_RESULTS_FILE"

if [ ! -f "$EVAL_RESULTS_FILE" ]; then
    echo "❌ Error: Evaluation failed to produce results file '$EVAL_RESULTS_FILE'"
    exit 1
fi

echo ""
echo "🎉 Pipeline Completed Successfully!"
if [ "$SKIP_GATE" = "1" ]; then
    echo "💾 LoRA Adapter (best eval loss, NOT gated, do not deploy before gating): $ADAPTER_PATH"
else
    echo "💾 Adapter to deploy (passed the gate): $GATED_ADAPTER"
    echo "   copied from $SELECTED_ADAPTER"
    echo "   (final_lora is the best-eval-loss checkpoint and is not the gated adapter)"
    echo "🚦 Gate report: ${GATE_RESULTS_FILE%.*}.md"
fi
echo "📊 Evaluation results for $EVAL_ADAPTER: $EVAL_RESULTS_FILE"
echo "========================================"
