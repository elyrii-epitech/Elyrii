"""Deterministic recovery/scoring/preflight tests, no inference dependencies needed."""
import csv
from dataclasses import replace
import importlib.metadata
import json
from pathlib import Path
from types import SimpleNamespace
import struct
import sys
import unittest
from unittest.mock import patch

from elyrii_ai.test import test_paired_generation as fixtures
from elyrii_ai.training import evaluate, preflight
from elyrii_ai.training.generation import generate_run
from elyrii_ai.training.run_store import atomic_json, locked, read_journal, safe_error
from elyrii_ai.training.scoring import score_saved_run, write_reports


class RecoveryTests(unittest.TestCase):
    setUp = fixtures.PairedGenerationTests.setUp

    def run_generation(self, **kwargs):
        settings = kwargs.pop('settings', self.settings)
        backend = kwargs.pop('backend', self.backend)
        return generate_run(self.cases, str(self.model), str(self.adapter), settings,
                            kwargs.pop('system_prompt', 'SYSTEM'), self.suite,
                            self.root / kwargs.pop('name', 'run'), lambda *args: backend,
                            preflight_fn=lambda *args: {'status': 'completed'}, **kwargs)

    def test_interrupt_resume_restores_generated_history_and_does_not_regenerate(self):
        settings = replace(self.settings, history='generated')
        original = self.backend.generate
        def interrupt(*args):
            if len(self.backend.calls) == 1:
                raise KeyboardInterrupt()
            return original(*args)
        self.backend.generate = interrupt
        with self.assertRaises(KeyboardInterrupt):
            self.run_generation(settings=settings)
        journal = self.root / 'run/generations.jsonl'
        before = journal.read_bytes()
        self.assertTrue(self.backend.closed)
        fresh = fixtures.FakeBackend()
        rows = self.run_generation(settings=settings, backend=fresh, resume=True)
        self.assertEqual(len(fresh.calls), 3)
        self.assertEqual(fresh.calls[0][0][1]['content'], 'base reply')
        self.assertTrue(journal.read_bytes().startswith(before))
        self.assertEqual(len({r['record_id'] for r in rows}), 4)
        self.assertTrue(all(r['status'] == 'completed' for r in rows))
        untouched = fixtures.FakeBackend()
        self.run_generation(settings=settings, backend=untouched, resume=True)
        self.assertEqual(untouched.calls, [])

    def test_trailing_write_repaired_but_committed_corruption_rejected(self):
        self.run_generation()
        path = self.root / 'run/generations.jsonl'
        before = path.read_bytes()
        with path.open('ab') as stream:
            stream.write(b'{"incomplete":')
        self.run_generation(resume=True)
        self.assertEqual(path.read_bytes(), before)
        self.assertTrue(list(path.parent.glob('*.tail-*')))
        with path.open('ab') as stream:
            stream.write(b'{bad committed row}\n')
        corrupt = path.read_bytes()
        with self.assertRaisesRegex(ValueError, 'Corrupt'):
            self.run_generation(resume=True)
        self.assertEqual(path.read_bytes(), corrupt)

    def test_duplicate_record_is_not_silently_deduplicated(self):
        self.run_generation()
        path = self.root / 'run/generations.jsonl'
        with path.open('ab') as stream:
            stream.write(path.read_bytes().splitlines(keepends=True)[0])
        with self.assertRaisesRegex(ValueError, 'Duplicate'):
            self.run_generation(resume=True)

    def test_incompatible_resume_leaves_manifest_and_outputs_unchanged(self):
        self.run_generation()
        path = self.root / 'run/manifest.json'
        original = path.read_bytes()
        for changes in ({'system_prompt': 'DIFFERENT'}, {'language_hints': {'fr': ' [FR]'}}, {'settings': replace(self.settings, seed=7)}, {'max_attempts': 5}):
            with self.assertRaisesRegex(ValueError, 'configuration mismatch'):
                self.run_generation(resume=True, **changes)
            self.assertEqual(path.read_bytes(), original)
        (self.adapter/'adapter_model.safetensors').write_bytes(b'changed weights')
        with self.assertRaisesRegex(ValueError, 'configuration mismatch'):
            self.run_generation(resume=True)

    def test_failed_generation_retry_is_bounded_and_export_has_one_row_per_key(self):
        self.backend.generate = lambda *args: (_ for _ in ()).throw(RuntimeError('hf_SECRET'))
        self.run_generation(max_attempts=2)
        self.run_generation(resume=True, retry_failed=True, max_attempts=2)
        recovery = fixtures.FakeBackend()
        self.run_generation(resume=True, retry_failed=True, max_attempts=2, backend=recovery)
        self.assertEqual(recovery.calls, [])
        summary = write_reports(self.root/'run')
        self.assertEqual(summary['status'], 'partial')
        self.assertEqual(summary['quality_status'], 'unassessed')
        with (self.root/'run/results.csv').open() as stream:
            rows = list(csv.DictReader(stream))
        self.assertEqual(len(rows), 2)
        self.assertTrue(all(r['status'] == 'failed' for r in rows))
        self.assertNotIn('hf_SECRET', (self.root/'run/generations.jsonl').read_text())

    def test_scoring_failure_then_scoring_only_retry_preserves_generations(self):
        self.run_generation()
        directory = self.root/'run'
        manifest_before = (directory/'manifest.json').read_bytes()
        outputs_before = (directory/'generations.jsonl').read_bytes()
        def broken():
            raise RuntimeError('Bearer SECRET_API_KEY')
        first = score_saved_run(directory, 'local_judge', {'revision': 'pinned'}, broken)
        self.assertEqual(first['stage']['status'], 'failed')
        second = score_saved_run(directory, 'local_judge', {'revision': 'pinned'},
                                 lambda: lambda row: {'rating': 2}, retry_failed=True)
        self.assertEqual(second['stage']['status'], 'completed')
        third = score_saved_run(directory, 'local_judge', {'revision': 'pinned'},
                                lambda: self.fail('Completed scores must be reused'))
        self.assertEqual(second['attempts'], third['attempts'])
        self.assertEqual((directory/'manifest.json').read_bytes(), manifest_before)
        self.assertEqual((directory/'generations.jsonl').read_bytes(), outputs_before)
        self.assertNotIn('SECRET_API_KEY', (directory/'scores/local_judge/scores.jsonl').read_text())
        with self.assertRaisesRegex(ValueError, 'configuration changed'):
            score_saved_run(directory, 'local_judge', {'revision': 'different'}, broken)

    def test_interrupted_scoring_and_trailing_write_resume_without_duplicate_scores(self):
        self.run_generation()
        directory = self.root/'run'
        seen = []
        def scorer(row):
            seen.append(row['record_id'])
            if len(seen) == 2:
                raise KeyboardInterrupt()
            return {'rating': 1}
        with self.assertRaises(KeyboardInterrupt):
            score_saved_run(directory, 'checks', {}, lambda: scorer)
        path = directory/'scores/checks/scores.jsonl'
        with path.open('ab') as stream:
            stream.write(b'{')
        retried = []
        def retry(row):
            retried.append(row['record_id'])
            return {'rating': 2}
        score_saved_run(directory, 'checks', {}, lambda: retry)
        self.assertEqual(len(retried), 1)
        self.assertNotEqual(retried[0], seen[0])
        self.assertEqual(len(read_journal(path)), 2)

    def test_score_retry_cap_and_reports_include_missing_semantics(self):
        self.run_generation()
        directory = self.root/'run'
        def broken():
            raise RuntimeError('OOM')
        score_saved_run(directory, 'judge', {}, broken, max_attempts=1)
        score_saved_run(directory, 'judge', {}, lambda: self.fail('Retry cap exceeded'), max_attempts=1, retry_failed=True)
        (directory/'semantic-preflight.json').write_text(json.dumps({'status':'pending'}))
        summary = write_reports(directory)
        self.assertEqual(summary['status'], 'partial')
        self.assertEqual(summary['stages']['scoring']['judge']['counts']['failed'], 2)

    def test_concurrent_writer_rejected_and_exports_protect_journals(self):
        self.run_generation()
        with locked(self.root/'run'):
            with self.assertRaisesRegex(ValueError, 'already in use'):
                self.run_generation(resume=True)
        with self.assertRaisesRegex(ValueError, 'overwrite'):
            write_reports(self.root/'run', self.root/'run/generations.jsonl')

    def test_completed_auto_precision_resume_reuses_recorded_dtype_without_gpu(self):
        self.run_generation()
        argv = ['--paired', '--adapter_path', str(self.adapter), '--model_path', str(self.model),
                '--prompts_file', str(self.suite), '--device', 'cpu', '--dtype', 'auto',
                '--quantization', 'none', '--run_dir', str(self.root/'run'), '--resume',
                '--generation_only']
        with patch.object(evaluate, 'load_test_prompts', return_value=self.cases), patch.object(evaluate, 'resolve_dtype', side_effect=AssertionError('Unexpected GPU precision probe')), patch('elyrii_ai.prompt.system_prompt.get_system_prompt', return_value='SYSTEM'):
            result = evaluate.main(argv)
        self.assertEqual(result, 0)

    def test_cli_scoring_only_never_loads_generation(self):
        self.run_generation()
        with patch.object(evaluate, 'generate_run') as generate, patch.object(evaluate, 'proxy_loader', return_value=lambda row: {'score':1}), patch.object(importlib.metadata, 'version', return_value='test'):
            result = evaluate.main(['--judge_saved', str(self.root/'run'), '--score', 'proxies'])
        self.assertEqual(result, 0)
        generate.assert_not_called()

    def test_legacy_generation_is_readable_for_scoring_but_not_resumable(self):
        import hashlib
        self.run_generation()
        directory = self.root/'run'
        records = read_journal(directory/'generations.jsonl')
        for row in records:
            for key in ('record_id', 'record_sha256', 'attempt', 'status'):
                row.pop(key)
            row['schema_version'] = 1
        data = ''.join(json.dumps(row)+'\n' for row in records).encode()
        (directory/'generations.jsonl').write_bytes(data)
        manifest = json.loads((directory/'manifest.json').read_text())
        manifest['schema_version'] = 1
        manifest['generations_sha256'] = hashlib.sha256(data).hexdigest()
        (directory/'manifest.json').write_text(json.dumps(manifest))
        before = (directory/'manifest.json').read_bytes()
        result = score_saved_run(directory, 'checks', {}, lambda: lambda row: {'valid': True})
        self.assertEqual(result['stage']['status'], 'completed')
        self.assertEqual((directory/'manifest.json').read_bytes(), before)
        self.assertEqual((directory/'generations.jsonl').read_bytes(), data)
        with self.assertRaisesRegex(ValueError, 'schema-v2'):
            self.run_generation(resume=True)

    def test_judge_oom_retains_other_scorers_and_generation(self):
        self.run_generation()
        directory = self.root/'run'
        score_saved_run(directory, 'deterministic', {}, lambda: lambda row: {'ok': True})
        before = (directory/'scores/deterministic/scores.jsonl').read_bytes()
        OutOfMemoryError = type('OutOfMemoryError', (RuntimeError,), {})
        def oom():
            raise OutOfMemoryError('allocator details token=SECRET')
        score_saved_run(directory, 'semantic', {}, oom)
        summary = write_reports(directory)
        self.assertEqual(summary['status'], 'partial')
        self.assertEqual(summary['stages']['scoring']['deterministic']['status'], 'completed')
        self.assertEqual(summary['stages']['scoring']['semantic']['status'], 'failed')
        self.assertEqual((directory/'scores/deterministic/scores.jsonl').read_bytes(), before)
        self.assertNotIn('SECRET', (directory/'scores/semantic/scores.jsonl').read_text())

    def test_atomic_checkpoint_failure_preserves_previous_manifest(self):
        path = self.root/'checkpoint.json'
        atomic_json(path, {'state': 'old'})
        with patch('elyrii_ai.training.run_store.os.replace', side_effect=OSError('interrupted')):
            with self.assertRaises(OSError):
                atomic_json(path, {'state': 'new'})
        self.assertEqual(json.loads(path.read_text()), {'state': 'old'})

    def test_model_load_failure_is_explicit_and_can_resume(self):
        def broken(*args):
            raise RuntimeError('token=hf_exception_leak_283')
        with self.assertRaises(RuntimeError):
            generate_run(self.cases, str(self.model), str(self.adapter), self.settings,
                         'SYSTEM', self.suite, self.root/'run', broken,
                         preflight_fn=lambda *args: {'status': 'completed'})
        manifest = json.loads((self.root/'run/manifest.json').read_text())
        self.assertEqual(manifest['stages']['generation']['status'], 'failed')
        self.assertNotIn('hf_exception_leak_283', json.dumps(manifest))
        rows = self.run_generation(resume=True)
        self.assertTrue(all(row['status'] == 'completed' for row in rows))
        manifest = json.loads((self.root/'run/manifest.json').read_text())
        self.assertNotIn('stage_error', manifest)

    def test_corrupt_manifest_rejected_before_resume(self):
        self.run_generation()
        path = self.root/'run/manifest.json'
        manifest = json.loads(path.read_text())
        manifest['settings']['seed'] = 999
        path.write_text(json.dumps(manifest))
        with self.assertRaisesRegex(ValueError, 'manifest integrity'):
            self.run_generation(resume=True)

    def test_export_preflight_does_not_claim_run_and_rejects_protected_paths(self):
        directory = self.root/'future-run'
        evaluate.validate_export_paths(directory, directory/'results.csv', None)
        self.assertFalse(directory.exists())
        with self.assertRaisesRegex(ValueError, 'overwrite'):
            evaluate.validate_export_paths(directory, directory/'manifest.json', None)
        with self.assertRaisesRegex(ValueError, 'separate paths'):
            evaluate.validate_export_paths(directory, None, directory/'results.csv')

    def test_pending_requested_scorer_keeps_report_partial(self):
        self.run_generation()
        directory = self.root/'run'
        (directory/'requested-stages.json').write_text(json.dumps({'scorers':['future_judge']}))
        summary = write_reports(directory)
        self.assertEqual(summary['status'], 'partial')
        self.assertEqual(summary['stages']['scoring']['future_judge']['counts']['pending'], 2)

    def test_failed_preflight_overwrites_stale_success_with_sanitized_failure(self):
        report = self.root/'preflight.json'
        report.write_text(json.dumps({'status':'completed'}))
        with patch.object(evaluate, 'model_preflight', side_effect=RuntimeError('token=SECRET')), patch.object(evaluate, 'load_test_prompts', return_value=self.cases):
            result = evaluate.main(['--base_only', '--model_path', str(self.model),
                                    '--prompts_file', str(self.suite), '--preflight_only', '--dtype', 'float16',
                                    '--preflight_report', str(report)])
        self.assertEqual(result, 1)
        self.assertEqual(json.loads(report.read_text())['status'], 'failed')
        self.assertNotIn('SECRET', report.read_text())

    def test_preflight_dependency_and_cache_failures_are_early_and_sanitized(self):
        with patch.object(importlib.metadata, 'version', side_effect=importlib.metadata.PackageNotFoundError):
            with self.assertRaisesRegex(ValueError, 'Missing torch'):
                preflight.dependencies('none')
        seen = {}
        def snapshot(*args, **kwargs):
            seen.update(kwargs)
            raise RuntimeError('https://user:SECRET@example.org')
        with patch.dict(sys.modules, {'huggingface_hub': SimpleNamespace(snapshot_download=snapshot)}):
            with self.assertRaisesRegex(ValueError, 'snapshot unavailable') as error:
                preflight.cached_model('owner/model', 'a'*40, preflight.Environment())
        self.assertTrue(seen['local_files_only'])
        self.assertNotIn('SECRET', str(error.exception))

    def test_preflight_cuda_memory_and_optional_judge_failure(self):
        cuda = SimpleNamespace(is_available=lambda: True, is_bf16_supported=lambda **kwargs: True,
                               get_device_capability=lambda: (7, 5),
                               empty_cache=lambda: None, mem_get_info=lambda: (1, 16*2**30),
                               get_device_name=lambda: 'test GPU')
        tensor = SimpleNamespace(sum=lambda: SimpleNamespace(item=lambda: 16))
        torch = SimpleNamespace(cuda=cuda, ones=lambda *args, **kw: tensor, version=SimpleNamespace(cuda='test'))
        with patch.dict(sys.modules, {'torch':torch}):
            with self.assertRaisesRegex(ValueError, 'Insufficient free CUDA'):
                preflight.memory_check({}, 100, replace(self.settings, device='cuda'), 128, 0)
            cuda.is_available=lambda: False
            with self.assertRaisesRegex(ValueError, 'not visible'):
                preflight.memory_check({}, 100, replace(self.settings, device='cuda'), 128, 0)
        with patch.object(preflight, 'model_preflight', side_effect=RuntimeError('token=SECRET')):
            result = preflight.optional_judge_preflight('owner/judge', 'a'*40, self.settings, preflight.Environment(), 2048)
        self.assertEqual(result['status'], 'failed')
        self.assertNotIn('SECRET', json.dumps(result))

    def test_preflight_detects_missing_and_truncated_shards_without_loading_weights(self):
        with self.assertRaisesRegex(ValueError, 'missing safetensors'):
            preflight.parameter_count(self.model)
        header = json.dumps({'weight': {'shape':[2], 'dtype':'F32', 'data_offsets':[0,8]}}).encode()
        path = self.model/'model.safetensors'
        path.write_bytes(struct.pack('<Q',len(header))+header+b'12345678')
        self.assertEqual(preflight.parameter_count(self.model), 2)
        path.write_bytes(path.read_bytes()[:-1])
        with self.assertRaisesRegex(ValueError, 'Truncated'):
            preflight.parameter_count(self.model)


if __name__ == '__main__':
    unittest.main()
