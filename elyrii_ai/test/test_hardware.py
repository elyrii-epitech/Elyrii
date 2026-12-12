"""Hardware policy tests require neither CUDA nor inference dependencies."""
from types import SimpleNamespace
from unittest.mock import Mock, patch
import unittest
import sys

from elyrii_ai.training.hardware import native_bf16_supported, resolve_dtype, validate_sequence_lengths, tokenizer_source


class HardwareTests(unittest.TestCase):
    def gpu(self, capability, native=True):
        cuda = SimpleNamespace(is_available=lambda: True,
                               get_device_capability=lambda: capability,
                               is_bf16_supported=Mock(return_value=native))
        return SimpleNamespace(cuda=cuda)

    def test_turing_uses_fp16_even_if_bf16_emulation_is_available(self):
        torch = self.gpu((7, 5), native=True)
        self.assertEqual(resolve_dtype('auto', 'cuda', torch), 'float16')
        self.assertFalse(native_bf16_supported(torch))
        with self.assertRaisesRegex(ValueError, 'Native bfloat16'):
            resolve_dtype('bfloat16', 'cuda', torch)

    def test_blackwell_uses_native_bf16_and_explicit_fp16_is_preserved(self):
        torch = self.gpu((12, 0))
        self.assertEqual(resolve_dtype('auto', 'cuda', torch), 'bfloat16')
        torch.cuda.is_bf16_supported.assert_called_with(including_emulation=False)
        self.assertEqual(resolve_dtype('float16', 'cuda', torch), 'float16')
        torch.cuda.is_bf16_supported.return_value = False
        self.assertEqual(resolve_dtype('auto', 'cuda', torch), 'float16')

    def test_cpu_auto_uses_float32_and_missing_cuda_is_actionable(self):
        self.assertEqual(resolve_dtype('auto', 'cpu'), 'float32')
        torch = SimpleNamespace(cuda=SimpleNamespace(is_available=lambda: False))
        with self.assertRaisesRegex(ValueError, 'not visible'):
            resolve_dtype('auto', 'cuda', torch)

    def test_offline_tokenizer_resolution_keeps_requested_revision(self):
        download = Mock(return_value='/cached/snapshot')
        with patch.dict(sys.modules, {'huggingface_hub': SimpleNamespace(snapshot_download=download)}):
            self.assertEqual(tokenizer_source('owner/model', 'a'*40, True), '/cached/snapshot')
        self.assertEqual(download.call_args.kwargs['revision'], 'a'*40)
        self.assertTrue(download.call_args.kwargs['local_files_only'])
        self.assertNotIn('model*.safetensors', download.call_args.kwargs['allow_patterns'])

    def test_training_sequence_guard_never_silently_truncates(self):
        rows = [{'input_ids':[1, 2, 3, 4]}]
        validate_sequence_lengths(rows, 4, 'train')
        with self.assertRaisesRegex(ValueError, 'MAX_MODEL_LEN'):
            validate_sequence_lengths(rows, 3, 'train')
        self.assertEqual(rows[0]['input_ids'], [1, 2, 3, 4])
        with self.assertRaises(ValueError):
            validate_sequence_lengths(rows, 0, 'train')


if __name__ == '__main__':
    unittest.main()
