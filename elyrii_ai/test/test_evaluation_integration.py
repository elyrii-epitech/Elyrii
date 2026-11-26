"""Optional training-stack tests: real tiny PEFT model, no GPU/downloads."""
import copy
import importlib.util
import json
import sys
import unittest
from unittest.mock import patch

DEPENDENCIES = ('torch', 'transformers', 'peft')
MISSING = [name for name in DEPENDENCIES if importlib.util.find_spec(name) is None]
if not MISSING:
    import torch
    from peft import LoraConfig, get_peft_model
    from transformers import GPT2Config, GPT2LMHeadModel
    from elyrii_ai.training import evaluate
    from elyrii_ai.training.generation import GenerationSettings, TransformersBackend
    from elyrii_ai.training.prompt_suite import load_test_prompts
    from elyrii_ai.training.benchmark.build import ROOT


@unittest.skipIf(MISSING, 'Optional evaluation dependencies missing: ' + ', '.join(MISSING))
class EvaluationIntegrationTests(unittest.TestCase):
    def backend(self):
        torch.manual_seed(42)
        backend = TransformersBackend.__new__(TransformersBackend)
        backend.torch = torch
        backend.settings = GenerationSettings(mode='paired', device='cpu', dtype='float32', quantization='none', max_new_tokens=4)
        backend.limit = 32
        model = GPT2LMHeadModel(GPT2Config(vocab_size=32, n_positions=32, n_embd=16, n_layer=1, n_head=2, eos_token_id=2))
        backend.model = get_peft_model(model, LoraConfig(r=2, lora_alpha=2, target_modules=['c_attn'], task_type='CAUSAL_LM'))
        # Nonzero adapter weights ensure this exercises an effective adapter.
        for name, parameter in backend.model.named_parameters():
            if 'lora_B' in name:
                torch.nn.init.normal_(parameter, std=.5)
        backend.model.eval()

        class Tokenizer:
            eos_token_id = 2
            pad_token_id = 2
            bos_token_id = 1

            def apply_chat_template(self, messages, **kwargs):
                self.messages = copy.deepcopy(messages)
                if kwargs.get('tokenize') is False:
                    return json.dumps(messages)
                assert kwargs['truncation'] is False
                return {'input_ids': torch.tensor([[1, 3, 4]]), 'attention_mask': torch.ones((1, 3), dtype=torch.long)}

            def decode(self, ids, **kwargs):
                return ' '.join(str(i) for i in ids if i != 2)

        backend.tokenizer = Tokenizer()
        return backend

    def test_real_peft_switching_restores_base_and_greedy_repeat(self):
        backend = self.backend()
        messages = [{'role': 'user', 'content': 'SYSTEM\n\nhello'}]
        params = backend.settings.parameters()
        base = backend.generate(messages, 'base', 42, params)
        adapter = backend.generate(messages, 'adapter', 42, params)
        again = backend.generate(messages, 'base', 42, params)
        self.assertEqual(base['output_token_ids'], again['output_token_ids'])
        self.assertEqual(base['adapter_activation'], 'disabled:default')
        self.assertEqual(adapter['adapter_activation'], 'enabled:default')
        self.assertEqual(base['input_tokens'], 3)
        self.assertLessEqual(base['output_tokens'], 4)
        # Verify disabling changes logits, even if argmax tokens happen to match.
        ids = torch.tensor([[1, 3, 4]])
        with torch.inference_mode():
            adapted = backend.model(ids).logits
            with backend.model.disable_adapter():
                original = backend.model(ids).logits
        self.assertFalse(torch.equal(adapted, original))
        backend.close()
        self.assertIsNone(backend.model)

    def test_no_silent_input_truncation(self):
        backend = self.backend()
        backend.limit = 4
        with patch.object(backend.model, 'generate') as generate:
            result = backend.generate([{'role': 'user', 'content': 'hello'}], 'base', 42, backend.settings.parameters())
        generate.assert_not_called()
        self.assertEqual(result['finish_reason'], 'input_too_long')
        self.assertFalse(result['input_truncated'])
        self.assertEqual(result['input_tokens'], 3)
        backend.close()

    def test_adapter_is_restored_even_when_base_generation_fails(self):
        backend = self.backend()
        with patch.object(backend.model, 'generate', side_effect=RuntimeError('failure')):
            with self.assertRaises(RuntimeError):
                backend.generate([{'role': 'user', 'content': 'hello'}], 'base', 42, backend.settings.parameters())
        self.assertEqual(backend.verify_activation('adapter'), 'enabled:default')
        backend.close()



if __name__ == '__main__':
    unittest.main()
