#!/bin/bash
# Elyrii LoRA sweep on the cleaned data, then the Ollama behaviour gate.
#
# Every run: r=16, dropout 0.1, 1 epoch, max_grad_norm 1.0, eval every 200
# steps on val_eval, early stopping (patience 2), all checkpoints kept.
#   A: alpha 16, lr 2e-5, all-linear     (preferred, standard scale 1.0)
#   B: alpha 16, lr 5e-5, all-linear
#   C: alpha 16, lr 2e-5, attention-only (ablation)
# LoRA alpha and learning rate both scale the update: pick by behaviour.
#
# Each run needs a GPU for hours. Prepare the data with the same prompt
# version (v2 by default, with its per-message language hint), then run from
# the repo root:
#   PROMPT_VERSION=2 MAX_MODEL_LEN=1536 python elyrii_ai/training/prepare_data.py --output_dir ./data/v3 ...
#   PROCESSED_DATA_DIR=./data/v3 MODEL_PATH=... EVAL_MODEL_REVISION=... \
#     bash elyrii_ai/training/run_sweep.sh [A B C]
# The gate needs a separate Ollama (see elyrii_ai/training/ollama_gate.py);
# set GATE_OLLAMA_URL, or SKIP_GATE=1 to train only. BASE_MODEL=nemo sweeps
# Mistral Nemo 12B instead of Mistral 7B (see base_model.sh); prepare the data
# with the same base model.
set -euo pipefail
export PYTHONPATH="$(pwd):${PYTHONPATH:-}"
export SETUPTOOLS_USE_DISTUTILS=stdlib

source "$(dirname "${BASH_SOURCE[0]}")/base_model.sh"
PROCESSED_DATA_DIR="${PROCESSED_DATA_DIR:?Set PROCESSED_DATA_DIR to a prepare_data.py output (with val_eval)}"
SWEEP_DIR="${SWEEP_DIR:-./output/sweep}"
COMPUTE_DTYPE="${COMPUTE_DTYPE:-auto}"
# Must be the MAX_MODEL_LEN the data was prepared with, or larger.
export MAX_MODEL_LEN="${MAX_MODEL_LEN:-1536}"
GATE_OLLAMA_URL="${GATE_OLLAMA_URL:-http://127.0.0.1:11435}"
# The prompt the adapters are trained and gated with; production must switch
# PROMPT_VERSION together with the adapter.
export PROMPT_VERSION="${PROMPT_VERSION:-2}"

if [ ! -d "$PROCESSED_DATA_DIR/val_eval" ]; then
    echo "❌ $PROCESSED_DATA_DIR has no val_eval split; run the new prepare_data.py first."
    exit 1
fi
prepared_version="$(python -c 'import json,sys; print(json.load(open(sys.argv[1])).get("prompt_version", 1))' "$PROCESSED_DATA_DIR/preprocessing_manifest.json")"
if [ "$prepared_version" != "$PROMPT_VERSION" ]; then
    echo "❌ $PROCESSED_DATA_DIR was prepared with prompt v$prepared_version, not v$PROMPT_VERSION."
    exit 1
fi

declare -A LR=([A]=2e-5 [B]=5e-5 [C]=2e-5)
declare -A PRESET=([A]=all-linear [B]=all-linear [C]=attention)
CONFIGS=("${@:-A B C}")
CONFIGS=(${CONFIGS[@]})
RUNS=()
for config in "${CONFIGS[@]}"; do
    [ -n "${LR[$config]:-}" ] || { echo "Unknown config $config (use A, B or C)"; exit 1; }
    out="$SWEEP_DIR/sweep_$config"
    RUNS+=("$out")
    if [ -f "$out/training_summary.json" ]; then
        # Only reuse a run trained on this data with this base model.
        if ! python - "$out/training_summary.json" "$PROCESSED_DATA_DIR/preprocessing_manifest.json" \
            "$MODEL_PATH" "$EVAL_MODEL_REVISION" "${LR[$config]}" "${PRESET[$config]}" <<'PY'
import hashlib, json, sys
summary_file, manifest, model, revision, lr, preset = sys.argv[1:]
summary = json.load(open(summary_file))
trained = summary.get("config", {})
wanted = {
    "prepared data": ((summary.get("data") or {}).get("manifest_sha256"),
                      hashlib.sha256(open(manifest, "rb").read()).hexdigest()),
    "base model": (trained.get("model_id"), model),
    "base revision": (trained.get("revision") or "", revision),
    "learning rate": (trained.get("lr"), float(lr)),
    "target preset": (trained.get("target_preset"), preset),
}
different = [name for name, (old, new) in wanted.items() if old != new]
if different:
    sys.exit("trained with a different " + ", ".join(different))
PY
        then
            echo "❌ $out holds another run (see above). Set SWEEP_DIR to a new directory, or move it away."
            exit 1
        fi
        echo "⏭️  $config already trained in $out"
        continue
    fi
    if compgen -G "$out/checkpoint-*" > /dev/null; then
        echo "❌ $out holds checkpoints of an unfinished run, which the gate would also serve."
        echo "   Set SWEEP_DIR to a new directory, or move it away."
        exit 1
    fi
    echo "==== Sweep $config: lr ${LR[$config]}, ${PRESET[$config]} ===="
    python elyrii_ai/training/train.py \
        --data_dir "$PROCESSED_DATA_DIR" \
        --output_dir "$out" \
        --model_id "$MODEL_PATH" \
        --revision "$EVAL_MODEL_REVISION" \
        --dtype "$COMPUTE_DTYPE" \
        --max_seq_length "$MAX_MODEL_LEN" \
        --epochs 1 \
        --lr "${LR[$config]}" \
        --lora_r 16 \
        --lora_alpha 16 \
        --lora_dropout 0.10 \
        --target_preset "${PRESET[$config]}" \
        --max_grad_norm 1.0 \
        --eval_steps 200 \
        --eval_batch "$EVAL_BATCH" \
        --embeddings_dtype "$EMBEDDINGS_DTYPE" \
        --early_stopping_patience 2
done

if [ "${SKIP_GATE:-0}" = "1" ]; then
    echo "SKIP_GATE=1: not gating. Later: PROMPT_VERSION=$PROMPT_VERSION python -m elyrii_ai.training.ollama_gate --ollama_base $GATE_BASE_MODEL --runs ${RUNS[*]}"
    exit 0
fi
python -m elyrii_ai.training.ollama_gate \
    --runs "${RUNS[@]}" \
    --ollama_url "$GATE_OLLAMA_URL" \
    --ollama_base "$GATE_BASE_MODEL" \
    --output_file "$SWEEP_DIR/gate/gate_results.csv"
