#!/bin/bash
# Elyrii Full Training Pipeline
# This script runs the data preparation, training, and evaluation steps in sequence.

set -e # Exit immediately if a command exits with a non-zero status

# Add the current directory to PYTHONPATH so that 'elyrii_ai' can be imported
export PYTHONPATH="$(pwd):$PYTHONPATH"

# Default configuration.
#
# Override these on the VM when needed, for example:
#   MODEL_PATH=/mnt/models/mistral_7B_instruct_v0.3 bash elyrii_ai/training/run_pipeline.sh
# If MODEL_PATH is a Hugging Face ID, export HF_TOKEN first for gated models.
MODEL_PATH="${MODEL_PATH:-mistralai/Mistral-7B-Instruct-v0.3}"
EVAL_MODEL_REVISION="${EVAL_MODEL_REVISION:-}"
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
EPOCHS="${EPOCHS:-1}"
# Sweep config A (preferred): alpha 16 = standard scale 1.0 with r=16, paired
# with a lower learning rate. See run_sweep.sh for configs A, B and C.
LR="${LR:-2e-5}"
LORA_ALPHA="${LORA_ALPHA:-16}"
LORA_DROPOUT="${LORA_DROPOUT:-0.10}"
TARGET_PRESET="${TARGET_PRESET:-all-linear}"
BATCH="${BATCH:-1}"
GRAD_ACC="${GRAD_ACC:-16}"
COMPUTE_DTYPE="${COMPUTE_DTYPE:-auto}"
# Conservative starting length for both 15 GiB Turing and 16 GiB Blackwell hosts.
export MAX_MODEL_LEN="${MAX_MODEL_LEN:-1024}"
MAX_STEPS="${MAX_STEPS:--1}"

echo "========================================"
echo "🚀 Starting Elyrii Training Pipeline"
echo "========================================"
echo "Model Path: $MODEL_PATH"
echo "Raw Datasets: $DATA_BASE_DIR"
echo "Processed Data: $PROCESSED_DATA_DIR"
echo "Output Directory: $OUTPUT_DIR"
echo "========================================"

# Step 1: Data Preparation
echo ""
echo "==== [1/3] Data Preparation ===="
if [ ! -d "$DATA_BASE_DIR" ]; then
    echo "❌ Error: Raw datasets directory '$DATA_BASE_DIR' not found."
    exit 1
fi

python elyrii_ai/training/prepare_data.py \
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
echo "==== [2/3] Model Training ===="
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
    --lora_alpha "$LORA_ALPHA" \
    --lora_dropout "$LORA_DROPOUT" \
    --target_preset "$TARGET_PRESET" \
    --batch "$BATCH" \
    --grad_acc "$GRAD_ACC"

ADAPTER_PATH="$OUTPUT_DIR/final_lora"
if [ ! -d "$ADAPTER_PATH" ]; then
    echo "❌ Error: Training failed to produce LoRA adapter in $ADAPTER_PATH"
    exit 1
fi
echo "✅ Model training successful!"


# Step 3: Evaluation
echo ""
echo "==== [3/3] Model Evaluation ===="
echo "Evaluation uses local CPU proxies after durable generation; no API judge."
python -m elyrii_ai.training.evaluate \
    --adapter_path "$ADAPTER_PATH" \
    --model_path "$MODEL_PATH" \
    --revision "$EVAL_MODEL_REVISION" \
    --dtype "$COMPUTE_DTYPE" \
    --score proxies \
    --output_file "$EVAL_RESULTS_FILE"

if [ ! -f "$EVAL_RESULTS_FILE" ]; then
    echo "❌ Error: Evaluation failed to produce results file '$EVAL_RESULTS_FILE'"
    exit 1
fi

echo ""
echo "🎉 Pipeline Completed Successfully!"
echo "💾 Final LoRA Adapter is saved at: $ADAPTER_PATH"
echo "📊 Evaluation results are saved at: $EVAL_RESULTS_FILE"
echo "========================================"
