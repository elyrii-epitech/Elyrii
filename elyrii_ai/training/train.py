"""
Elyrii Training Script
======================

This script fine-tunes a Mistral 7B or Nemo 12B model using QLoRA (Quantized Low-Rank Adaptation)
for the Elyrii emotional assistant.

It expects a dataset prepared by `prepare_data.py` containing tokenized chat sessions.
The training uses 4-bit quantization to fit within consumer/cloud GPU VRAM limits.

Usage:
    python train.py --data_dir ./data --output_dir ./output

Evaluation runs every --eval_steps on the fixed ``val_eval`` subset written by
prepare_data.py (or a fixed sample of ``val``) and at the final step. Training
stops early when eval loss has not improved for --early_stopping_patience evals.
Every checkpoint is kept so evaluate.py --gate can choose between them, and no
adapter whose lora_B tensors are all zero is ever saved.

"""

import os, torch, argparse
import hashlib
import json
import numpy as np
import logging
from dataclasses import dataclass
from typing import Any, Dict, List, Sequence

from transformers import (
    AutoModelForCausalLM,
    BitsAndBytesConfig,
    EarlyStoppingCallback,
    Trainer,
    TrainerCallback,
    TrainingArguments,
    PreTrainedTokenizerBase,
)
from peft import (
    LoraConfig,
    get_peft_model,
    prepare_model_for_kbit_training,
    TaskType
)
from datasets import load_from_disk
from dotenv import load_dotenv
from elyrii_ai.training.hardware import (
    load_tokenizer, resolve_dtype, tokenizer_source, validate_sequence_lengths, vocabulary_sha256,
)

try:
    from elyrii_ai.training.adapter_checks import (
        ZeroAdapterError, assert_trained_adapter, model_lora_b_all_zero,
    )
except ImportError:  # Run as a script from elyrii_ai/training.
    from adapter_checks import ZeroAdapterError, assert_trained_adapter, model_lora_b_all_zero

torch.serialization.add_safe_globals([
    np._core.multiarray._reconstruct,
    np.ndarray,
    np.dtype,
    np.dtypes.UInt32DType,
    np.core.multiarray._reconstruct # Adding the older path just in case
])

# Load environment variables from .env file
load_dotenv()

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s - %(levelname)s - %(message)s"
)
logger = logging.getLogger(__name__)

LORA_TARGET_PRESETS = {
    "qv": ["q_proj", "v_proj"],
    "attention": ["q_proj", "k_proj", "v_proj", "o_proj"],
    "mlp": ["gate_proj", "up_proj", "down_proj"],
    "all-linear": [
        "q_proj",
        "k_proj",
        "v_proj",
        "o_proj",
        "gate_proj",
        "up_proj",
        "down_proj",
    ],
}


def preferred_compute_dtype(requested='auto') -> torch.dtype:
    return getattr(torch, resolve_dtype(requested, 'cuda', torch))


def _find_subsequence(sequence: Sequence[int], pattern: Sequence[int], start: int = 0) -> int:
    """Return the first index of pattern in sequence, or -1 if absent."""
    if not pattern or len(pattern) > len(sequence):
        return -1

    max_start = len(sequence) - len(pattern)
    for idx in range(start, max_start + 1):
        if list(sequence[idx : idx + len(pattern)]) == list(pattern):
            return idx
    return -1


def _find_first_subsequence(
    sequence: Sequence[int], patterns: Sequence[Sequence[int]], start: int = 0
) -> tuple[int, int]:
    """Return the first index and matched length for any pattern."""
    best_idx = -1
    best_len = 0

    for pattern in patterns:
        idx = _find_subsequence(sequence, pattern, start)
        if idx != -1 and (best_idx == -1 or idx < best_idx):
            best_idx = idx
            best_len = len(pattern)

    return best_idx, best_len


class NoSupervisedTokensError(ValueError):
    """The example has no target for causal language modeling."""


@dataclass
class AssistantOnlyDataCollator:
    """Pads examples and masks loss to assistant completions only.

    Mistral Instruct chat templates use [INST] ... [/INST] assistant_text. The
    default language-modeling collator trains on the prompt too, which can make a
    small LoRA overfit template/user tokens and collapse generation. This collator
    only labels tokens after each [/INST] marker until the next [INST] marker.
    """

    tokenizer: PreTrainedTokenizerBase
    label_pad_token_id: int = -100
    train_on_inputs: bool = False

    def __post_init__(self) -> None:
        # Encoding a standalone marker with SentencePiece can prepend whitespace
        # tokens that are absent inside a conversation. Use the registered IDs.
        self.response_template_ids = [self._marker_ids("[/INST]")]
        self.instruction_template_ids = [self._marker_ids("[INST]")]

    def _marker_ids(self, marker: str) -> List[int]:
        token_id = self.tokenizer.convert_tokens_to_ids(marker)
        if token_id is None or token_id == self.tokenizer.unk_token_id:
            raise ValueError(f"Tokenizer does not define the Mistral marker {marker!r}.")
        # Some saved LlamaTokenizer configurations omit these control tokens
        # from all_special_ids even though they have dedicated vocabulary IDs.
        if self.tokenizer.convert_ids_to_tokens(token_id) != marker:
            raise ValueError(f"Mistral marker {marker!r} must have a dedicated vocabulary token.")
        return [token_id]

    def __call__(self, features: List[Dict[str, Any]]) -> Dict[str, torch.Tensor]:
        # Saved rows also carry metadata (source, group_id) that pad() cannot handle.
        features = [
            {key: feature[key] for key in ("input_ids", "attention_mask") if key in feature}
            for feature in features
        ]
        batch = self.tokenizer.pad(
            features,
            padding=True,
            return_tensors="pt",
        )

        input_ids = batch["input_ids"]
        labels = input_ids.clone()

        if self.train_on_inputs:
            labels[batch["attention_mask"] == 0] = self.label_pad_token_id
            self._validate_labels(labels)
            batch["labels"] = labels
            return batch

        labels.fill_(self.label_pad_token_id)

        for row_idx, attention_mask in enumerate(batch["attention_mask"]):
            positions = attention_mask.nonzero(as_tuple=True)[0]
            ids = input_ids[row_idx, positions].tolist()
            seq_len = len(ids)
            search_from = 0

            while True:
                response_marker, marker_len = _find_first_subsequence(
                    ids, self.response_template_ids, search_from
                )
                if response_marker == -1:
                    break

                response_start = response_marker + marker_len
                next_instruction, _ = _find_first_subsequence(
                    ids, self.instruction_template_ids, response_start
                )
                response_end = next_instruction if next_instruction != -1 else seq_len

                if response_start < response_end:
                    response_positions = positions[response_start:response_end]
                    labels[row_idx, response_positions] = input_ids[
                        row_idx, response_positions
                    ]

                search_from = response_end

        self._validate_labels(labels)
        batch["labels"] = labels
        return batch

    def _validate_labels(self, labels: torch.Tensor) -> None:
        # Causal LM loss shifts labels by one; position zero is never a target.
        invalid = (labels[:, 1:] != self.label_pad_token_id).sum(dim=1) == 0
        if invalid.any():
            rows = invalid.nonzero(as_tuple=True)[0].tolist()
            raise NoSupervisedTokensError(
                f"Examples at batch rows {rows} have no supervised tokens after "
                "causal shifting. Check assistant responses, truncation, and tokenizer "
                "markers; training on these examples would produce invalid loss."
            )


def filter_supervised_examples(dataset, collator, split):
    """Check each saved row with the training mask before loading the model."""
    keep = []
    rejected_sample = []
    for index, example in enumerate(dataset):
        try:
            collator([example])
        except NoSupervisedTokensError:
            if len(rejected_sample) < 10:
                rejected_sample.append(index)
        else:
            keep.append(index)

    if rejected_sample:
        logger.warning(
            "%s: skipping %d/%d rows with no supervised tokens. First row indices: %s",
            split, len(dataset) - len(keep), len(dataset), rejected_sample,
        )
    if not keep:
        raise ValueError(f"No usable examples in {split}. Check the data and tokenizer markers.")
    return dataset if len(keep) == len(dataset) else dataset.select(keep, keep_in_memory=True)


class ElyriiTrainer(Trainer):
    """Trainer that records every step's gradient norm and never saves a zero adapter."""

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        # Pre-clipping total gradient norm per optimizer step.
        self.grad_norms: Dict[int, float] = {}

    def _maybe_log_save_evaluate(self, tr_loss, grad_norm, *args, **kwargs):
        # Called after every optimizer step (and once more at epoch end for the
        # same step, hence the dict keyed by step).
        if grad_norm is not None:
            value = grad_norm.item() if hasattr(grad_norm, "item") else float(grad_norm)
            self.grad_norms[self.state.global_step] = value
        return super()._maybe_log_save_evaluate(tr_loss, grad_norm, *args, **kwargs)

    def clipping_stats(self) -> Dict[str, Any]:
        # The fp16 loss scaler skips steps whose gradients overflow (inf/nan norm).
        norms = [norm for norm in self.grad_norms.values() if np.isfinite(norm)]
        limit = self.args.max_grad_norm
        clipped = sum(norm > limit for norm in norms) if limit and limit > 0 else 0
        return {
            "max_grad_norm": limit,
            "steps_with_grad_norm": len(norms),
            "overflow_steps": len(self.grad_norms) - len(norms),
            "clipped_steps": clipped,
            "clip_rate": round(clipped / len(norms), 4) if norms else None,
            "grad_norm_median": float(np.median(norms)) if norms else None,
            "grad_norm_max": max(norms) if norms else None,
        }

    def log(self, logs: Dict[str, float], *args, **kwargs) -> None:
        if "loss" in logs and self.grad_norms:
            stats = self.clipping_stats()
            logs["clip_rate_so_far"] = stats["clip_rate"]
        super().log(logs, *args, **kwargs)

    def save_model(self, output_dir: str | None = None, _internal_call: bool = False):
        if model_lora_b_all_zero(self.model):
            raise ZeroAdapterError(
                f"Refusing to save to {output_dir or self.args.output_dir}: every lora_B tensor is "
                "zero, so the adapter would leave the base model unchanged. Check the learning "
                "rate, the trainable parameters and the supervised labels."
            )
        super().save_model(output_dir, _internal_call=_internal_call)


class EvaluateAtFinalStep(TrainerCallback):
    """Evaluate and checkpoint at the last step too, not only every eval_steps."""

    def on_step_end(self, args, state, control, **kwargs):
        if state.max_steps and state.global_step >= state.max_steps:
            control.should_evaluate = True
            control.should_save = True
        return control


def fixed_eval_subset(data_dir: str, val_ds, size: int, seed: int):
    """The same eval rows for every run: prepare_data's val_eval, or a seeded sample."""
    path = os.path.join(data_dir, "val_eval")
    if os.path.isdir(path):
        subset = load_from_disk(path)
        logger.info("Using fixed eval subset %s (%d rows)", path, len(subset))
    elif size and len(val_ds) > size:
        indices = sorted(np.random.default_rng(seed).choice(len(val_ds), size=size, replace=False).tolist())
        subset = val_ds.select(indices)
        logger.info("Using a fixed %d-row sample of val (seed %d)", size, seed)
    else:
        subset = val_ds
    # Length-sorted batches waste less padding with a larger eval batch.
    lengths = [len(ids) for ids in subset["input_ids"]]
    return subset.select(sorted(range(len(subset)), key=lengths.__getitem__))


def check_prepared_tokenizer(data_dir: str, tokenizer) -> None:
    """Refuse data tokenised for another base model: its token IDs would mean other text."""
    path = os.path.join(data_dir, "preprocessing_manifest.json")
    if not os.path.isfile(path):
        return
    with open(path, encoding="utf-8") as stream:
        manifest = json.load(stream)
    prepared = manifest.get("tokenizer_sha256")
    if prepared and prepared != vocabulary_sha256(tokenizer):
        raise ValueError(f"{data_dir} was tokenised for {manifest.get('tokenizer_source')}, not for this base "
                         "model. Run prepare_data.py again with the --model_path you train.")


def keep_embeddings_in(model, dtype: torch.dtype) -> None:
    """Undo prepare_model_for_kbit_training's float32 cast of the embeddings and lm_head.

    Both are frozen. With Mistral Nemo's 131k vocabulary they hold 671M parameters
    each, and in float32 (5.4 GB) training does not fit on a 15 GiB GPU.
    """
    for module in (model.get_input_embeddings(), model.get_output_embeddings()):
        module.to(dtype)
    torch.cuda.empty_cache()


def data_identity(data_dir: str) -> Dict[str, Any]:
    """Which prepared data this run used, so run_sweep.sh and the gate can tell runs apart."""
    path = os.path.join(data_dir, "preprocessing_manifest.json")
    if not os.path.isfile(path):
        return {"manifest_sha256": None, "prompt_version": None}
    with open(path, "rb") as stream:
        content = stream.read()
    # Manifests older than prompt_version were always prepared with v1.
    return {"manifest_sha256": hashlib.sha256(content).hexdigest(),
            "prompt_version": json.loads(content).get("prompt_version", 1)}


def parse_args() -> argparse.Namespace:
    """Parses command-line arguments for training configuration."""
    parser = argparse.ArgumentParser(description="Fine-tune a Mistral model for Elyrii using QLoRA")

    parser.add_argument(
        "--epochs",
        type=int,
        default=1,
        help="Number of training epochs. Keep low for style/persona LoRAs to avoid response collapse."
    )
    parser.add_argument(
        "--lr",
        type=float,
        default=5e-5,
        help="Learning rate. Lower defaults reduce overfitting and silent LoRA collapse."
    )
    parser.add_argument(
        "--batch",
        type=int,
        default=1,
        help="Per-device training batch size."
    )
    parser.add_argument(
        "--grad_acc",
        type=int,
        default=16,
        help="Gradient accumulation steps. (Effective batch = batch * grad_acc)"
    )
    parser.add_argument(
        "--lora_r",
        type=int,
        default=16,
        help="LoRA rank."
    )
    parser.add_argument(
        "--lora_alpha",
        type=int,
        default=16,
        help="LoRA alpha. Effective adapter scale is lora_alpha / lora_r (16/16 = 1.0, the standard scale). "
             "Learning rate also scales the update: compare runs by behaviour, not alpha alone."
    )
    parser.add_argument(
        "--lora_dropout",
        type=float,
        default=0.10,
        help="LoRA dropout. Higher values make the adapter less brittle on small datasets."
    )
    parser.add_argument(
        "--target_preset",
        type=str,
        default="all-linear",
        choices=sorted(LORA_TARGET_PRESETS.keys()),
        help="LoRA target module preset. 'all-linear' is stronger than q/v but keeps alpha modest."
    )
    parser.add_argument(
        "--target_modules",
        type=str,
        default=None,
        help="Optional comma-separated LoRA target modules. Overrides --target_preset."
    )
    parser.add_argument(
        "--train_on_inputs",
        action="store_true",
        help="Use the old behavior: train loss on prompt/template tokens as well as assistant responses."
    )
    parser.add_argument("--max_grad_norm", type=float, default=1.0,
                        help="Gradient clipping threshold. The clip rate over all steps is logged.")
    parser.add_argument("--eval_steps", type=int, default=200,
                        help="Evaluate (and checkpoint) every N optimizer steps, and at the final step.")
    parser.add_argument("--eval_subset_size", type=int, default=400,
                        help="Rows in the fixed eval subset when data_dir has no val_eval split.")
    parser.add_argument("--eval_batch", type=int, default=4, help="Per-device eval batch size.")
    parser.add_argument("--early_stopping_patience", type=int, default=2,
                        help="Stop after this many evals without eval-loss improvement (0 disables).")
    parser.add_argument("--logging_steps", type=int, default=10)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument(
        "--data_dir",
        type=str,
        default="./data",
        help="Directory containing 'train' and 'val' dataset folders."
    )
    parser.add_argument(
        "--output_dir",
        type=str,
        default="./output",
        help="Directory to save checkpoints and the final model."
    )
    parser.add_argument(
        "--model_id",
        type=str,
        default="mistralai/Mistral-7B-Instruct-v0.3",
        help="Hugging Face model ID to fine-tune.",
    )
    parser.add_argument(
        "--resume_from_checkpoint",
        type=str,
        default=None,
        help="Path to a specific checkpoint to resume from (e.g., ./output/checkpoint-3000) or 'True' to find the latest.",
    )

    parser.add_argument('--dtype', choices=['auto', 'float16', 'bfloat16', 'float32'], default='auto')
    parser.add_argument('--embeddings_dtype', choices=['float32', 'compute'], default='float32',
                        help='Dtype of the frozen embeddings and lm_head: float32 (peft default) or the '
                             'compute dtype, which Mistral Nemo needs to fit on a 15 GiB GPU')
    parser.add_argument('--max_seq_length', type=int, help='Reject longer prepared rows; does not truncate them')
    parser.add_argument('--optim', choices=['paged_adamw_8bit', 'adamw_torch'], default='paged_adamw_8bit')
    parser.add_argument('--max_steps', type=int, default=-1, help='Optional bounded training smoke run')
    parser.add_argument('--revision', help='Pinned base/tokenizer revision, shared with evaluation')
    parser.add_argument('--local_files_only', action='store_true')
    return parser.parse_args()

def main():
    """Main training execution flow."""
    args = parse_args()
    compute_dtype = preferred_compute_dtype(args.dtype)
    if args.batch < 1 or args.grad_acc < 1 or args.lora_r < 1:
        raise ValueError('Batch size, gradient accumulation and LoRA rank must be positive')
    if args.max_steps == 0 or args.max_steps < -1:
        raise ValueError('max_steps must be -1 or positive')
    if args.max_seq_length is not None and args.max_seq_length <= 1:
        raise ValueError('max_seq_length must be greater than one')
    source_kwargs = {'revision': args.revision, 'local_files_only': args.local_files_only}

    logger.info(f"Initializing training for model: {args.model_id}")
    logger.info(f"Data directory: {args.data_dir}")
    logger.info(f"Output directory: {args.output_dir}")

    tokenizer = load_tokenizer(tokenizer_source(args.model_id, args.revision, args.local_files_only))

    # Mistral/Llama tokenizers often lack a pad token.
    # Setting it to eos_token is a standard workaround.
    if tokenizer.pad_token is None:
        tokenizer.pad_token = tokenizer.eos_token
    check_prepared_tokenizer(args.data_dir, tokenizer)

    try:
        train_ds = load_from_disk(os.path.join(args.data_dir, "train"))
        val_ds = load_from_disk(os.path.join(args.data_dir, "val"))
    except FileNotFoundError as e:
        logger.error(f"Error loading datasets: {e}")
        logger.error("   Make sure you ran 'prepare_data.py' first.")
        exit(1)

    validate_sequence_lengths(train_ds, args.max_seq_length, "train")
    validate_sequence_lengths(val_ds, args.max_seq_length, "val")

    collator = AssistantOnlyDataCollator(
        tokenizer=tokenizer,
        train_on_inputs=args.train_on_inputs,
    )

    train_ds = filter_supervised_examples(train_ds, collator, "train")
    eval_ds = filter_supervised_examples(
        fixed_eval_subset(args.data_dir, val_ds, args.eval_subset_size, args.seed), collator, "val_eval"
    )

    # QLoRA configuration using 4-bit quantization
    use_bf16 = compute_dtype == torch.bfloat16
    logger.info(f"QLoRA compute dtype: {compute_dtype}")

    quantization_config = BitsAndBytesConfig(
        load_in_4bit=True,
        bnb_4bit_quant_type="nf4",
        bnb_4bit_compute_dtype=compute_dtype,
        bnb_4bit_use_double_quant=True,
    )

    model = AutoModelForCausalLM.from_pretrained(
        args.model_id,
        quantization_config=quantization_config,
        device_map={"": 0},
        dtype=compute_dtype,
        low_cpu_mem_usage=True,
        attn_implementation="sdpa",
        **source_kwargs,
    )

    # Avoid use_cache warnings and unnecessary memory during gradient checkpointed training.
    model.config.use_cache = False

    # Prepare model for k-bit training (casts layer norms and head to float32 for stability)
    model = prepare_model_for_kbit_training(
        model, use_gradient_checkpointing=True,
        gradient_checkpointing_kwargs={"use_reentrant": False})

    if args.embeddings_dtype == "compute":
        keep_embeddings_in(model, compute_dtype)

    if args.target_modules:
        target_modules = [
            module.strip() for module in args.target_modules.split(",") if module.strip()
        ]
    else:
        target_modules = LORA_TARGET_PRESETS[args.target_preset]

    if not target_modules:
        raise ValueError("At least one LoRA target module must be configured.")

    logger.info(f"LoRA target modules: {target_modules}")
    logger.info(f"LoRA effective scale: {args.lora_alpha / args.lora_r:.4f}")

    # LoRA configuration. Defaults are intentionally moderate; targeting all
    # linear transformer projections gives the adapter more capacity without
    # returning to the previous alpha=32 scale that caused response collapse.
    lora_cfg = LoraConfig(
        r=args.lora_r,
        lora_alpha=args.lora_alpha,
        target_modules=target_modules,
        lora_dropout=args.lora_dropout,
        bias="none",
        revision=args.revision,
        task_type=TaskType.CAUSAL_LM
    )
    model = get_peft_model(model, lora_cfg)
    model.print_trainable_parameters()

    steps_per_epoch = max(1, len(train_ds) // (args.batch * args.grad_acc))
    logger.info(
        "~%d optimizer steps per epoch; eval every %d steps on %d rows, plus the final step.",
        steps_per_epoch, args.eval_steps, len(eval_ds),
    )

    training_args = TrainingArguments(
        output_dir=args.output_dir,
        per_device_train_batch_size=args.batch,
        per_device_eval_batch_size=args.eval_batch,
        gradient_accumulation_steps=args.grad_acc,
        learning_rate=args.lr,
        num_train_epochs=args.epochs,
        fp16=compute_dtype == torch.float16,
        bf16=use_bf16,
        tf32=False,
        gradient_checkpointing=True,
        gradient_checkpointing_kwargs={"use_reentrant": False},
        optim=args.optim,
        prediction_loss_only=True,
        dataloader_num_workers=0,
        dataloader_pin_memory=False,
        max_steps=args.max_steps,
        eval_strategy="steps",
        eval_steps=args.eval_steps,
        save_strategy="steps",
        save_steps=args.eval_steps,
        logging_steps=args.logging_steps,
        load_best_model_at_end=True,
        metric_for_best_model="eval_loss",
        greater_is_better=False,
        report_to="none",
        # Keep every checkpoint: evaluate.py --gate picks between them by behaviour.
        save_total_limit=None,
        max_grad_norm=args.max_grad_norm,
        warmup_ratio=0.03,
        lr_scheduler_type="cosine",
        seed=args.seed,
    )

    callbacks = [EvaluateAtFinalStep()]
    if args.early_stopping_patience > 0:
        callbacks.append(EarlyStoppingCallback(early_stopping_patience=args.early_stopping_patience))

    trainer = ElyriiTrainer(
        model=model,
        args=training_args,
        train_dataset=train_ds,
        eval_dataset=eval_ds,
        data_collator=collator,
        callbacks=callbacks,
    )

    logger.info("Starting training...")

    resume_path = args.resume_from_checkpoint
    if resume_path == "True" or resume_path == "true":
        resume_path = True

    trainer.train(resume_from_checkpoint=resume_path)

    clipping = trainer.clipping_stats()
    logger.info(
        "Gradient clipping: %s of %s steps above max_grad_norm=%s (clip rate %s, median norm %.3f); "
        "%s more steps skipped on gradient overflow",
        clipping["clipped_steps"], clipping["steps_with_grad_norm"], clipping["max_grad_norm"],
        clipping["clip_rate"], clipping["grad_norm_median"] or float("nan"), clipping["overflow_steps"],
    )

    # load_best_model_at_end restored the checkpoint with the lowest eval loss.
    final_path = os.path.join(args.output_dir, "final_lora")
    logger.info(f"Training complete. Saving best-eval-loss adapter to {final_path}")
    trainer.save_model(final_path)
    assert_trained_adapter(final_path)

    summary = {
        "config": {**vars(args), "lora_scale": args.lora_alpha / args.lora_r, "target_modules": target_modules},
        "data": data_identity(args.data_dir),
        "train_rows": len(train_ds),
        "eval_rows": len(eval_ds),
        "global_step": trainer.state.global_step,
        "max_steps": trainer.state.max_steps,
        "stopped_early": trainer.state.global_step < trainer.state.max_steps,
        "best_checkpoint": trainer.state.best_model_checkpoint,
        "best_eval_loss": trainer.state.best_metric,
        "evals": [
            {"step": row["step"], "eval_loss": row["eval_loss"]}
            for row in trainer.state.log_history if "eval_loss" in row
        ],
        "clipping": clipping,
        "grad_norms": {str(step): norm for step, norm in sorted(trainer.grad_norms.items())},
    }
    with open(os.path.join(args.output_dir, "training_summary.json"), "w", encoding="utf-8") as stream:
        json.dump(summary, stream, indent=2)
    logger.info("Wrote %s", os.path.join(args.output_dir, "training_summary.json"))

if __name__ == "__main__":
    main()
