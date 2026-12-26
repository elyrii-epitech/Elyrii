"""Offline regressions and a small CPU LoRA training smoke test.

Run from the repository root with the training dependencies installed:
    python -m unittest elyrii_ai.test.test_training -v

Uses the local elyrii_lora tokenizer (override with ELYRII_TEST_TOKENIZER).
No base-model weights are downloaded or production adapters modified.
"""

import json
import math
import os
import tempfile
import unittest
from importlib.util import find_spec
from pathlib import Path

# The default AI CI environment installs requirements.txt, not the optional
# training stack. Check availability before imports without hiding broken
# installations or errors in the production training modules.
TRAINING_DEPENDENCIES = (
    "torch", "datasets", "peft", "safetensors", "transformers",
    "accelerate", "numpy", "dotenv", "sentencepiece",
)
missing_dependencies = [name for name in TRAINING_DEPENDENCIES if find_spec(name) is None]
if not missing_dependencies:
    import torch
    from datasets import Dataset
    from peft import LoraConfig, get_peft_model, get_peft_model_state_dict
    from safetensors.torch import load_file
    from transformers import (
        MistralConfig, MistralForCausalLM,
        Trainer, TrainerCallback, TrainingArguments, set_seed,
    )

    from elyrii_ai.training.hardware import load_tokenizer, vocabulary_sha256
    from elyrii_ai.training.prepare_data import render_conversation, reply_prefix, tokenize_function
    from elyrii_ai.training.train import (
        AssistantOnlyDataCollator, ElyriiTrainer, EvaluateAtFinalStep, LORA_TARGET_PRESETS,
        check_prepared_tokenizer, filter_supervised_examples, keep_embeddings_in,
    )
    from elyrii_ai.training.adapter_checks import ZeroAdapterError, assert_trained_adapter


@unittest.skipIf(
    missing_dependencies,
    "Optional training dependencies missing: " + ", ".join(missing_dependencies)
    + "; install elyrii_ai/training/requirements.txt to run training tests",
)
class TrainingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        path = Path(os.getenv("ELYRII_TEST_TOKENIZER", "elyrii_lora"))
        if not (path / "tokenizer_config.json").exists():
            raise unittest.SkipTest("Set ELYRII_TEST_TOKENIZER to a local Mistral tokenizer")
        cls.tokenizer = load_tokenizer(path)
        cls.tokenizer.pad_token = cls.tokenizer.eos_token

    def setUp(self):
        self.tokenizer.padding_side = "right"
        self.collator = AssistantOnlyDataCollator(self.tokenizer)

    def feature(self, messages):
        text = self.tokenizer.apply_chat_template(
            messages, tokenize=False, add_generation_prompt=False,
        )
        batch = tokenize_function({"text": [text]}, self.tokenizer)
        return {key: value[0] for key, value in batch.items()}

    def conversation(self, answer="Hi there."):
        return self.feature([
            {"role": "user", "content": "Hello"},
            {"role": "assistant", "content": answer},
        ])

    def test_single_turn_and_no_duplicate_bos(self):
        feature = self.conversation()
        self.assertEqual(feature["input_ids"][0], self.tokenizer.bos_token_id)
        self.assertNotEqual(feature["input_ids"][1], self.tokenizer.bos_token_id)
        labels = self.collator([feature])["labels"][0]
        self.assertEqual(
            self.tokenizer.decode(labels[labels != -100]), "Hi there.</s>",
        )

    def test_multiturn_masks_users_and_keeps_both_answers(self):
        feature = self.feature([
            {"role": "user", "content": "Hello"},
            {"role": "assistant", "content": "Hi there."},
            {"role": "user", "content": "How are you?"},
            {"role": "assistant", "content": "I am here to listen."},
        ])
        labels = self.collator([feature])["labels"][0]
        self.assertEqual(
            self.tokenizer.decode(labels[labels != -100]),
            "Hi there.</s> I am here to listen.</s>",
        )

    def test_context_rows_are_supervised_on_the_reply_only(self):
        import json
        from elyrii_ai.training import prepare_data as prepare
        from elyrii_ai.training.context_prompt import load_context_budget
        budget = load_context_budget(os.getenv("ELYRII_TEST_TOKENIZER", "elyrii_lora"), local_files_only=True)
        rows = [json.loads(line) for line in prepare.CURATED_CONTEXT_FILE.read_text(encoding="utf-8").splitlines()]
        # One stored record holds literal [INST] and [/INST] text, which must not open a target.
        self.assertTrue(any("[/INST]" in json.dumps(row["context"]) for row in rows))
        for row in rows:
            example = prepare.format_curated(row, allow_unreviewed=True)
            tokens = prepare.tokenize_example(example, self.tokenizer, 4096, budget)
            labels = self.collator([tokens])["labels"][0]
            self.assertEqual(self.tokenizer.decode(labels[labels != -100]), row["messages"][1]["content"] + "</s>", row["id"])

    def test_context_rows_in_nemo_format_are_supervised_on_the_reply_only(self):
        import json
        from elyrii_ai.test.nemo_like import nemo_tokenizer_folder
        from elyrii_ai.training import prepare_data as prepare
        from elyrii_ai.training.context_prompt import load_context_budget
        from elyrii_ai.training.hardware import load_tokenizer
        lines = prepare.CURATED_CONTEXT_FILE.read_text(encoding="utf-8").splitlines()
        with tempfile.TemporaryDirectory(prefix="elyrii-nemo-") as folder:
            source = nemo_tokenizer_folder(folder, lines)
            tokenizer, budget = load_tokenizer(source), load_context_budget(source)
        tokenizer.pad_token = tokenizer.eos_token
        collator = AssistantOnlyDataCollator(tokenizer)
        for row in map(json.loads, lines):
            tokens = prepare.tokenize_example(prepare.format_curated(row, allow_unreviewed=True), tokenizer, 4096, budget)
            labels = collator([tokens])["labels"][0]
            self.assertEqual(tokenizer.decode(labels[labels != -100]), row["messages"][1]["content"] + "</s>", row["id"])

    def test_padding_is_masked_but_real_eos_is_supervised(self):
        for side in ("left", "right"):
            with self.subTest(side=side):
                self.tokenizer.padding_side = side
                batch = self.collator([
                    self.conversation(),
                    self.conversation("Tell me more about how you feel today."),
                ])
                self.assertTrue(torch.all(batch["labels"][batch["attention_mask"] == 0] == -100))
                for labels in batch["labels"]:
                    self.assertEqual(int(labels[labels != -100][-1]), self.tokenizer.eos_token_id)

    def test_user_only_is_rejected_even_in_mixed_batch(self):
        prompt = self.feature([{"role": "user", "content": "Hello"}])
        with self.assertRaisesRegex(ValueError, "no supervised tokens"):
            self.collator([self.conversation(), prompt])

    def test_truncated_answer_is_rejected(self):
        feature = self.conversation()
        marker = self.tokenizer.convert_tokens_to_ids("[/INST]")
        end = feature["input_ids"].index(marker) + 1
        with self.assertRaisesRegex(ValueError, "no supervised tokens"):
            self.collator([{key: value[:end] for key, value in feature.items()}])

    def test_missing_marker_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "no supervised tokens"):
            self.collator([{"input_ids": [1, 42, 2], "attention_mask": [1, 1, 1]}])

    def test_preflight_with_saved_tokenized_rows(self):
        prompt = self.feature([{"role": "user", "content": "Hello"}])
        answer = self.conversation()
        dataset = Dataset.from_list([prompt, answer])
        filtered = filter_supervised_examples(dataset, self.collator, "train")
        self.assertEqual(list(filtered), [answer])
        with self.assertRaisesRegex(ValueError, "No usable examples in val"):
            filter_supervised_examples(dataset.select([0]), self.collator, "val")
        full_loss = AssistantOnlyDataCollator(self.tokenizer, train_on_inputs=True)
        self.assertIs(filter_supervised_examples(dataset, full_loss, "train"), dataset)

    def test_cpu_lora_training_updates_and_save(self):
        set_seed(42)
        # Small random model, real Mistral tokenizer and production collator.
        model = MistralForCausalLM(MistralConfig(
            vocab_size=len(self.tokenizer), hidden_size=32, intermediate_size=64,
            num_hidden_layers=1, num_attention_heads=4, num_key_value_heads=2,
            max_position_embeddings=256, use_cache=False,
            attn_implementation="eager",
        ))
        model = get_peft_model(model, LoraConfig(
            r=16, lora_alpha=4, lora_dropout=0.10,
            target_modules=LORA_TARGET_PRESETS["all-linear"],
            bias="none", task_type="CAUSAL_LM",
        ))
        before = {k: v.detach().clone() for k, v in get_peft_model_state_dict(model).items()}
        self.assertTrue(all(torch.count_nonzero(v) == 0 for k, v in before.items() if "lora_B" in k))
        examples = [self.conversation(), self.conversation("I am here to listen.")]
        batch = self.collator(examples)
        model.eval()
        with torch.no_grad():
            initial_loss = model(**batch).loss.item()
        self.assertTrue(math.isfinite(initial_loss))

        gradient_norms = []

        class CheckGradients(TrainerCallback):
            def on_pre_optimizer_step(callback_self, args, state, control, **kwargs):
                gradients = [p.grad for p in kwargs["model"].parameters() if p.requires_grad and p.grad is not None]
                if not gradients or not all(torch.isfinite(g).all() for g in gradients):
                    raise AssertionError("Missing or nonfinite adapter gradients")
                norm = sum(g.float().square().sum().item() for g in gradients) ** 0.5
                if norm == 0:
                    raise AssertionError("All adapter gradients are zero")
                gradient_norms.append(norm)

        with tempfile.TemporaryDirectory(prefix="elyrii-training-smoke-", dir="/mnt/workspace/tmp") as output:
            trainer = Trainer(
                model=model,
                args=TrainingArguments(
                    output_dir=output, use_cpu=True, max_steps=5,
                    per_device_train_batch_size=2, learning_rate=5e-5,
                    max_grad_norm=0.3, lr_scheduler_type="cosine", warmup_ratio=0.03,
                    logging_steps=1, logging_nan_inf_filter=False,
                    save_strategy="no", report_to="none", disable_tqdm=True,
                ),
                train_dataset=Dataset.from_list(examples),
                data_collator=self.collator, callbacks=[CheckGradients()],
            )
            result = trainer.train()
            self.assertTrue(math.isfinite(result.training_loss))
            losses = [row["loss"] for row in trainer.state.log_history if "loss" in row]
            self.assertEqual(len(losses), 5)
            self.assertTrue(all(math.isfinite(loss) for loss in losses))
            self.assertEqual(len(gradient_norms), 5)
            model.eval()
            with torch.no_grad():
                final_loss = model(**batch).loss.item()
            self.assertTrue(math.isfinite(final_loss))
            trainer.save_model(output)
            saved = load_file(str(Path(output) / "adapter_model.safetensors"))
            changed = [key for key in before if not torch.equal(before[key], saved[key])]
            b_keys = [key for key in saved if "lora_B" in key]
            self.assertTrue(changed)
            self.assertTrue(all(torch.count_nonzero(saved[key]) > 0 for key in b_keys))
            self.assertTrue(all(torch.isfinite(value).all() for value in saved.values()))
            print(f"SMOKE: initial_loss={initial_loss:.6f}, final_loss={final_loss:.6f}, "
                  f"finite_steps={len(losses)}, changed_tensors={len(changed)}/{len(before)}, "
                  f"nonzero_B={len(b_keys)}/{len(b_keys)}")

    def tiny_lora_model(self):
        set_seed(42)
        model = MistralForCausalLM(MistralConfig(
            vocab_size=len(self.tokenizer), hidden_size=32, intermediate_size=64,
            num_hidden_layers=1, num_attention_heads=4, num_key_value_heads=2,
            max_position_embeddings=256, use_cache=False, attn_implementation="eager",
        ))
        return get_peft_model(model, LoraConfig(
            r=16, lora_alpha=16, lora_dropout=0.10, target_modules=LORA_TARGET_PRESETS["attention"],
            bias="none", task_type="CAUSAL_LM",
        ))

    def elyrii_trainer(self, model, output, **overrides):
        examples = [self.conversation(), self.conversation("I am here to listen.")]
        options = dict(
            output_dir=output, use_cpu=True, max_steps=3, per_device_train_batch_size=2,
            learning_rate=5e-5, logging_steps=1, save_strategy="no", report_to="none", disable_tqdm=True,
        )
        options.update(overrides)
        return ElyriiTrainer(
            model=model, args=TrainingArguments(**options),
            train_dataset=Dataset.from_list(examples), eval_dataset=Dataset.from_list(examples),
            data_collator=self.collator, callbacks=[EvaluateAtFinalStep()],
        )

    def test_clip_rate_covers_every_step_and_final_step_is_evaluated(self):
        with tempfile.TemporaryDirectory(prefix="elyrii-clip-", dir="/mnt/workspace/tmp") as output:
            # eval_steps beyond max_steps: only the final-step callback can trigger evaluation.
            trainer = self.elyrii_trainer(self.tiny_lora_model(), output, max_grad_norm=1e-6,
                                          eval_strategy="steps", eval_steps=100)
            trainer.train()
            stats = trainer.clipping_stats()
            self.assertEqual(stats["steps_with_grad_norm"], 3)
            self.assertEqual(stats["clipped_steps"], 3)
            self.assertEqual(stats["clip_rate"], 1.0)
            self.assertEqual([row["step"] for row in trainer.state.log_history if "eval_loss" in row], [3])
            self.assertIn("clip_rate_so_far", next(row for row in trainer.state.log_history if "loss" in row))

    def test_overflow_steps_do_not_hide_the_gradient_norms(self):
        with tempfile.TemporaryDirectory(prefix="elyrii-overflow-") as output:
            trainer = self.elyrii_trainer(self.tiny_lora_model(), output, max_grad_norm=1.0)
            trainer.grad_norms = {1: math.nan, 2: 3.0, 3: 0.5, 4: math.inf}
            stats = trainer.clipping_stats()
        self.assertEqual((stats["overflow_steps"], stats["steps_with_grad_norm"]), (2, 2))
        self.assertEqual((stats["clipped_steps"], stats["clip_rate"]), (1, 0.5))
        self.assertEqual((stats["grad_norm_median"], stats["grad_norm_max"]), (1.75, 3.0))

    def test_embeddings_can_stay_in_the_compute_dtype(self):
        model = self.tiny_lora_model()
        keep_embeddings_in(model, torch.float16)
        self.assertEqual(model.get_input_embeddings().weight.dtype, torch.float16)
        self.assertEqual(model.get_output_embeddings().weight.dtype, torch.float16)
        self.assertTrue(all(p.dtype == torch.float32 for p in model.parameters() if p.requires_grad))

    def nemo_like_tokenizer(self, folder):
        """Same file layout and turn format as Mistral Nemo: tokenizer.json only, no space before replies."""
        from tokenizers import AddedToken, Tokenizer, decoders, models, pre_tokenizers
        alphabet = sorted(pre_tokenizers.ByteLevel.alphabet())
        specials = ["<unk>", "<s>", "</s>", "[INST]", "[/INST]"]
        backend = Tokenizer(models.BPE(vocab={t: i for i, t in enumerate(specials + alphabet)}, merges=[]))
        backend.pre_tokenizer = pre_tokenizers.ByteLevel(add_prefix_space=False)
        backend.decoder = decoders.ByteLevel()
        backend.add_special_tokens([AddedToken(t, special=True) for t in specials])
        backend.save(str(Path(folder) / "tokenizer.json"))
        (Path(folder) / "config.json").write_text(json.dumps({"model_type": "mistral", "transformers_version": "4.43.0.dev0"}))
        (Path(folder) / "tokenizer_config.json").write_text(json.dumps({
            "tokenizer_class": "PreTrainedTokenizerFast", "bos_token": "<s>", "eos_token": "</s>", "unk_token": "<unk>",
            "added_tokens_decoder": {"3": {"content": "[INST]", "special": True}},
            "chat_template": "{% if messages[0].role == 'system' %}{% set system = messages[0].content + '\\n\\n' %}"
                             "{% set messages = messages[1:] %}{% endif %}<s>{% for m in messages %}"
                             "{% if m.role == 'user' %}[INST]{{ system if loop.last and system }}{{ m.content }}[/INST]"
                             "{% else %}{{ m.content }}</s>{% endif %}{% endfor %}"}))
        return load_tokenizer(folder)

    def test_nemo_format_is_rendered_and_masked_without_the_v03_space(self):
        messages = [{"role": "user", "content": "Salut"}, {"role": "assistant", "content": "Bonjour."},
                    {"role": "user", "content": "Ça va mal."}, {"role": "assistant", "content": "Je t'écoute."}]
        with tempfile.TemporaryDirectory(prefix="elyrii-nemo-") as folder:
            tokenizer = self.nemo_like_tokenizer(folder)
        tokenizer.pad_token = tokenizer.eos_token
        self.assertEqual((reply_prefix(tokenizer), reply_prefix(self.tokenizer)), ("", " "))
        text = render_conversation(messages, tokenizer, "SYS")
        self.assertEqual(text, "<s>[INST]Salut[/INST]Bonjour.</s>[INST]SYS\n\nÇa va mal.[/INST]Je t'écoute.</s>")
        row = {key: value[0] for key, value in tokenize_function({"text": [text]}, tokenizer).items()}
        labels = AssistantOnlyDataCollator(tokenizer)([row])["labels"][0]
        self.assertEqual(tokenizer.decode(labels[labels != -100]), "Bonjour.</s>Je t'écoute.</s>")

    def test_data_tokenised_for_another_base_model_is_refused(self):
        with tempfile.TemporaryDirectory(prefix="elyrii-vocab-") as folder:
            check_prepared_tokenizer(folder, self.tokenizer)  # Older data has no manifest.
            manifest = Path(folder) / "preprocessing_manifest.json"
            manifest.write_text(json.dumps({"tokenizer_sha256": vocabulary_sha256(self.tokenizer)}))
            check_prepared_tokenizer(folder, self.tokenizer)
            manifest.write_text(json.dumps({"tokenizer_sha256": "0" * 64, "tokenizer_source": "owner/other"}))
            with self.assertRaisesRegex(ValueError, "tokenised for owner/other"):
                check_prepared_tokenizer(folder, self.tokenizer)

    def test_zero_adapter_is_never_saved(self):
        with tempfile.TemporaryDirectory(prefix="elyrii-zero-", dir="/mnt/workspace/tmp") as output:
            model = self.tiny_lora_model()  # Fresh LoRA: every lora_B is zero.
            trainer = self.elyrii_trainer(model, output)
            with self.assertRaises(ZeroAdapterError):
                trainer.save_model(str(Path(output) / "zero"))
            self.assertFalse((Path(output) / "zero" / "adapter_model.safetensors").exists())
            trainer.train()
            trainer.save_model(str(Path(output) / "trained"))
            stats = assert_trained_adapter(Path(output) / "trained")
            self.assertGreater(stats["nonzero_lora_B_tensors"], 0)


if __name__ == "__main__":
    unittest.main()
