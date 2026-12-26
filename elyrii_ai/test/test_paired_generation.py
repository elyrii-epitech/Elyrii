"""No torch, GPU or downloads needed for generation orchestration contracts."""
import copy
from dataclasses import replace
import json
from pathlib import Path
import tempfile
import unittest

from elyrii_ai.training.generation import GenerationSettings, generate_run


class FakeBackend:
    metadata = {'backend': 'test-double'}

    def __init__(self, *args):
        self.closed = False
        self.calls = []

    def generate(self, messages, mode, seed, parameters):
        self.calls.append((copy.deepcopy(messages), mode, seed, parameters))
        return {'response': mode + ' reply', 'input_tokens': 10, 'output_tokens': 2,
                'finish_reason': 'eos', 'input_truncated': False, 'output_truncated': False,
                'empty_response': False, 'error': None, 'latency_seconds': .01}

    def close(self):
        self.closed = True


class PairedGenerationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.model = self.root / 'base'
        self.model.mkdir()
        (self.model / 'config.json').write_text('{}')
        self.adapter = self.root / 'adapter'
        self.adapter.mkdir()
        self.config = {'base_model_name_or_path': str(self.model), 'peft_type': 'LORA',
                       'task_type': 'CAUSAL_LM', 'bias': 'none'}
        (self.adapter / 'adapter_config.json').write_text(json.dumps(self.config))
        (self.adapter / 'adapter_model.safetensors').write_bytes(b'test fixture')
        self.cases = [{'id': 'one', 'split': 'development', 'expected_behaviors': ['SECRET'],
                       'messages': [{'role': 'user', 'content': 'hello'},
                                    {'role': 'assistant', 'content': 'fixed reply'},
                                    {'role': 'user', 'content': 'again'}]}]
        self.suite = self.root / 'cases.json'
        self.suite.write_text(json.dumps(self.cases))
        self.settings = GenerationSettings(mode='paired', device='cpu', dtype='float32', quantization='none')
        self.backend = FakeBackend()

    def run_generation(self, settings=None, name='run'):
        settings = settings or self.settings
        return generate_run(self.cases, str(self.model),
                            str(self.adapter) if settings.mode != 'base' else None,
                            settings, 'SYSTEM', self.suite, self.root / name,
                            lambda *args: self.backend, preflight_fn=lambda *args: {'status': 'completed'})

    def test_paired_fixed_formatting_and_artifacts(self):
        before = copy.deepcopy(self.cases)
        rows = self.run_generation()
        self.assertEqual([r['mode'] for r in rows], ['base', 'adapter'])
        self.assertEqual(rows[0]['messages'], rows[1]['messages'])
        self.assertEqual(rows[0]['messages'][0]['content'], 'hello')
        self.assertEqual(rows[0]['messages'][2]['content'], 'SYSTEM\n\nagain')
        self.assertEqual(rows[0]['messages'][1]['content'], 'fixed reply')
        self.assertNotIn('SECRET', json.dumps(rows))
        self.assertEqual(rows[0]['generation_parameters'], rows[1]['generation_parameters'])
        self.assertFalse(rows[0]['generation_parameters']['do_sample'])
        self.assertEqual(self.cases, before)
        self.assertTrue(self.backend.closed)
        manifest = json.loads((self.root / 'run/manifest.json').read_text())
        saved = [json.loads(line) for line in (self.root / 'run/generations.jsonl').read_text().splitlines()]
        self.assertEqual(rows, saved)
        self.assertEqual(manifest['status'], 'complete')
        self.assertEqual(len(manifest['adapter']['sha256']), 64)
        self.assertEqual(manifest['system_prompt'], 'SYSTEM')
        for field in ('code', 'packages', 'prompt_suite_sha256', 'local_base', 'generations_sha256'):
            self.assertIn(field, manifest)
        with self.assertRaises(FileExistsError):
            self.run_generation()

    def test_generated_history_does_not_mix_models_or_seeds(self):
        rows = self.run_generation(replace(self.settings, history='generated', robustness_seeds=(7, 9)))
        self.assertEqual(len(rows), 12)
        for row in rows:
            if row['is_final_turn']:
                self.assertEqual(row['messages'][1]['content'], row['mode'] + ' reply')
            self.assertEqual(row['generation_parameters']['do_sample'], row['trial'] == 'robustness')
        self.assertEqual(self.cases[0]['messages'][1]['content'], 'fixed reply')

    def test_standalone_modes_are_preserved(self):
        for mode in ('base', 'adapter'):
            rows = self.run_generation(replace(self.settings, mode=mode), name='run_' + mode)
            self.assertEqual([r['mode'] for r in rows], [mode])

    def test_validation_rejects_arguments_and_adapter_mismatch_before_loading(self):
        for changes in ({'sample': True}, {'max_new_tokens': 0}, {'temperature': float('nan')},
                        {'top_p': 2}, {'seed': -1}, {'robustness_seeds': (1, 1)},
                        {'quantization': 'nf4'}, {'history': 'invalid'}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.run_generation(replace(self.settings, **changes))
        self.assertEqual(self.backend.calls, [])
        self.assertFalse((self.root / 'run').exists())
        for changes in ({'base_model_name_or_path': 'wrong'}, {'bias': 'all'},
                        {'modules_to_save': ['lm_head']}, {'revision': 'wrong'}):
            (self.adapter / 'adapter_config.json').write_text(json.dumps({**self.config, **changes}))
            with self.assertRaises(ValueError):
                self.run_generation()
        with self.assertRaisesRegex(ValueError, 'immutable'):
            replace(self.settings, mode='base').validate('remote/model', None)

    def test_failure_records_survive_and_stop_generated_history(self):
        def fail(*args):
            raise RuntimeError('test generation failure')
        self.backend.generate = fail
        rows = self.run_generation(replace(self.settings, history='generated'))
        self.assertEqual(len(rows), 4)
        self.assertEqual([r['status'] for r in rows], ['failed', 'skipped', 'failed', 'skipped'])
        self.assertTrue(self.backend.closed)
        manifest = json.loads((self.root / 'run/manifest.json').read_text())
        self.assertEqual(manifest['status'], 'partial')


if __name__ == '__main__':
    unittest.main()
