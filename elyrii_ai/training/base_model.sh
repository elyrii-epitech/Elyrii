# Base-model settings shared by run_pipeline.sh and run_sweep.sh (sourced, not run).
#
#   BASE_MODEL=mistral-7b  Mistral-7B-Instruct-v0.3, what production serves (default)
#   BASE_MODEL=nemo        Mistral-Nemo-Instruct-2407 (12B), under test
#
# Every value can still be set on its own. A custom MODEL_PATH gets no default
# revision: set EVAL_MODEL_REVISION to the commit SHA that goes with it.
BASE_MODEL="${BASE_MODEL:-mistral-7b}"
case "$BASE_MODEL" in
    mistral-7b)
        default_model_path="mistralai/Mistral-7B-Instruct-v0.3"
        default_revision="c170c708c41dac9275d15a8fff4eca08d52bab71"
        GATE_BASE_MODEL="${GATE_BASE_MODEL:-mistral:7b-instruct-v0.3-q4_K_M}"
        EVAL_BATCH="${EVAL_BATCH:-4}"
        EMBEDDINGS_DTYPE="${EMBEDDINGS_DTYPE:-float32}"
        ;;
    nemo)
        default_model_path="mistralai/Mistral-Nemo-Instruct-2407"
        default_revision="04d8a90549d23fc6bd7f642064003592df51e9b3"
        GATE_BASE_MODEL="${GATE_BASE_MODEL:-mistral-nemo:12b-instruct-2407-q4_K_M}"
        # Needed to fit 15 GiB: out of memory without them even at 1,024 tokens, where
        # they peak at 11.3 GiB. Expect about 13 GiB at 1,536 (docs/training/hardware.md).
        EVAL_BATCH="${EVAL_BATCH:-1}"
        EMBEDDINGS_DTYPE="${EMBEDDINGS_DTYPE:-compute}"
        export PYTORCH_CUDA_ALLOC_CONF="${PYTORCH_CUDA_ALLOC_CONF:-expandable_segments:True}"
        ;;
    *)
        echo "❌ Unknown BASE_MODEL '$BASE_MODEL' (use mistral-7b or nemo)."
        exit 1
        ;;
esac
MODEL_PATH="${MODEL_PATH:-$default_model_path}"
if [ "$MODEL_PATH" = "$default_model_path" ]; then
    EVAL_MODEL_REVISION="${EVAL_MODEL_REVISION:-$default_revision}"
else
    EVAL_MODEL_REVISION="${EVAL_MODEL_REVISION:-}"
fi
