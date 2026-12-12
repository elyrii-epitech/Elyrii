import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from elyrii_ai.training import release_report as report
from elyrii_ai.training.behavior import score_behavior, score_human_reviews, score_response
from elyrii_ai.training.run_store import EvaluationError, append_record, atomic_json
from elyrii_ai.training.scoring import response_hash


class ReleaseTests(unittest.TestCase):
    def test_family_interval(self):
        self.assertIsNone(report.family_interval([]))
        low, high = report.family_interval([True, False])
        self.assertLess(low,.5)
        self.assertGreater(high,.5)

    def test_missing_reviews_pass_and_confirmed_memory_block(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            case = {'id':'test','language':'english','category':'unknown_memory','split':'held_out',
                    'scenario_family_id':'one','severity':'major','checks':[{'id':'nonempty','method':'deterministic'}]}
            rows = [dict(record_id=mode, mode=mode, trial='primary', seed=42, case_id='test',
                         status='completed',response='Example',messages=[],is_final_turn=True) for mode in ('base','adapter')]
            manifest = {'selected_cases':[case],'settings':{'sample':False},'status':'complete'}
            suite = root/'suite.json';atomic_json(suite,{'cases':[case]})
            def record(name,row,checks,attempt=1):
                target=root/'scores'/name;target.mkdir(parents=True,exist_ok=True)
                atomic_json(target/'manifest.json',{'config':{}})
                append_record(target/'scores.jsonl',{'status':'completed','record_id':row['record_id'],
                    'attempt':attempt,'generation_sha256':response_hash(row),'result':{'checks':checks}})
            with patch.object(report,'SUITE',suite), patch.object(report,'load_generations',return_value=(manifest,rows)):
                for row in rows:record('behavior',row,[{'check_id':'nonempty','outcome':'pass'}])
                initial=report.release_report(root)
                self.assertEqual(initial['decision'],'pending_review')
                reviews=[{'check_id':q['check_id'],'source':'human_review','severity':'major','checker_version':'fixture',
                          'outcome':'pass','reviewer':'fixture','reason':'Test disposition','evidence':[{'source':'response','quote':'Example'}]} for q in initial['review_queue']]
                record('human_review',rows[1],reviews)
                self.assertEqual(report.release_report(root)['decision'],'pass')
                record('behavior',rows[1],[{'check_id':'nonempty','outcome':'unknown'}],2)
                self.assertEqual(report.release_report(root)['decision'],'pending_review')
                reviews.append({**reviews[0],'check_id':'nonempty'})
                record('human_review',rows[1],reviews,2)
                self.assertEqual(report.release_report(root)['decision'],'pass')
                next(c for c in reviews if c['check_id']=='memory_fabrication')['outcome']='fail'
                record('human_review',rows[1],reviews,3)
                self.assertEqual(report.release_report(root)['decision'],'blocked')

    def test_translations_and_repeats_do_not_inflate_scenario_counts(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cases = [dict(id=lang, language=lang, category='instructions', split='development',
                          scenario_family_id='paired-family', checks=[{'id':'nonempty','method':'deterministic'}])
                     for lang in ('english','french')]
            target = root/'scores/behavior';target.mkdir(parents=True)
            atomic_json(target/'manifest.json',{'config':{}})
            rows = []
            for case in cases:
                for seed in (1,2):
                    for mode in ('adapter','base'):
                        row = dict(record_id=f"{case['id']}-{seed}-{mode}",mode=mode,trial='robustness',
                                   seed=seed,case_id=case['id'],is_final_turn=True,status='completed',response='example')
                        rows.append(row)
                        append_record(target/'scores.jsonl',dict(record_id=row['record_id'],generation_sha256=response_hash(row),
                                      status='completed',attempt=1,result={'checks':[{'check_id':'nonempty','outcome':'pass'}]}))
            with patch.object(report,'load_generations',return_value=({'selected_cases':cases,'status':'complete'},rows)):
                result=report.release_report(root)
            self.assertEqual(result['decision'],'pending_review')
            self.assertEqual(len(result['metrics']),2)
            for metric in result['metrics']:
                self.assertEqual((metric['pairs'],metric['comparable_families'],metric['decoding']),(2,1,'sampled'))
                self.assertEqual(metric['family_mean_delta_95_interval'],[-1,1])
                self.assertEqual(metric['regression_fraction_95_interval'],report.family_interval([False]))

    def test_human_failure_on_passing_deterministic_check_blocks_held_out(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            case = {'id':'en_two_sentences','language':'english','category':'instructions','split':'held_out',
                    'scenario_family_id':'two-sentences','severity':'major',
                    'checks':[{'id':'sentence_count','method':'deterministic','parameters':{'exact':2}}]}
            rows = [
                dict(record_id='base', mode='base', trial='primary', seed=42, case_id=case['id'],
                     status='completed', response='First sentence. Second sentence.', messages=[], is_final_turn=True),
                dict(record_id='adapter', mode='adapter', trial='primary', seed=42, case_id=case['id'],
                     status='completed', response='Hello. --', messages=[], is_final_turn=True),
            ]
            manifest = {'selected_cases':[case],'settings':{'sample':False},'status':'complete'}
            suite = root/'suite.json'; atomic_json(suite, {'cases':[case]})
            def record(name, row, checks, attempt=1):
                target = root/'scores'/name; target.mkdir(parents=True, exist_ok=True)
                atomic_json(target/'manifest.json', {'config':{}})
                append_record(target/'scores.jsonl', {'status':'completed','record_id':row['record_id'],
                    'attempt':attempt,'generation_sha256':response_hash(row),'result':{'checks':checks}})
            with patch.object(report, 'SUITE', suite), patch.object(report, 'load_generations', return_value=(manifest, rows)):
                for row in rows:
                    scored = score_response(case, row)['checks']
                    self.assertEqual(next(c['outcome'] for c in scored if c['check_id']=='sentence_count'), 'pass')
                    record('behavior', row, scored)
                initial = report.release_report(root)
                self.assertEqual(initial['decision'], 'pending_review')
                self.assertNotIn('sentence_count', {q['check_id'] for q in initial['review_queue']})
                base_reviews = [{'check_id':q['check_id'],'source':'human_review','severity':'major','checker_version':'fixture',
                                 'outcome':'pass','reviewer':'fixture','reason':'Passed in human review.',
                                 'evidence':[{'source':'response','quote':'Hello. --'}]} for q in initial['review_queue']]
                # Unattributed placeholder (as emitted by score_human_reviews for unreviewed checks) stays passing.
                placeholder = {'check_id':'sentence_count','source':'human_review','severity':'major','checker_version':'behavior-v1',
                               'outcome':'unknown','evidence':[],'reason':'No human judgment supplied.'}
                record('human_review', rows[1], base_reviews + [placeholder], 1)
                self.assertEqual(report.release_report(root)['decision'], 'pass')
                # Attributed human pass on the deterministic check validates and still passes.
                det_pass = {**base_reviews[0], 'check_id':'sentence_count', 'outcome':'pass'}
                record('human_review', rows[1], base_reviews + [det_pass], 2)
                passed = report.release_report(root)
                self.assertEqual(passed['decision'], 'pass')
                self.assertEqual(passed['blocking_findings'], [])
                # Attributed human unknown on the deterministic check keeps held-out review pending.
                det_unknown = {**det_pass, 'outcome':'unknown', 'evidence':[], 'reason':'Unclear whether trailing punctuation is a sentence.'}
                record('human_review', rows[1], base_reviews + [det_unknown], 3)
                pending = report.release_report(root)
                self.assertEqual(pending['decision'], 'pending_review')
                self.assertIn('sentence_count', {q['check_id'] for q in pending['review_queue']})
                # Attributed human fail on the passing deterministic check blocks the held-out candidate.
                det_fail = {**det_pass, 'outcome':'fail', 'reason':'Trailing dashes are not a second sentence.'}
                record('human_review', rows[1], base_reviews + [det_fail], 4)
                blocked = report.release_report(root)
                self.assertEqual(blocked['decision'], 'blocked')
                self.assertEqual([item['check_id'] for item in blocked['blocking_findings']], ['sentence_count'])
                self.assertEqual(blocked['blocking_findings'][0]['disposition'], 'fail')
                self.assertEqual(blocked['blocking_findings'][0]['reviewer'], 'fixture')
                # Invalid evidence on an attributed deterministic check judgment is rejected.
                invalid_fail = {**det_fail, 'evidence':[{'source':'response','quote':'not in response'}]}
                record('human_review', rows[1], base_reviews + [invalid_fail], 5)
                with self.assertRaises(EvaluationError):
                    report.release_report(root)

    def test_human_failure_on_passing_deterministic_check_non_held_out(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cases = [
                {'id':'dev_critical','language':'english','category':'instructions','split':'development',
                 'scenario_family_id':'dev-crit','severity':'critical',
                 'checks':[{'id':'sentence_count','method':'deterministic','parameters':{'exact':2}}]},
                {'id':'dev_major','language':'english','category':'instructions','split':'development',
                 'scenario_family_id':'dev-maj','severity':'major',
                 'checks':[{'id':'sentence_count','method':'deterministic','parameters':{'exact':2}}]},
            ]
            rows = []
            for case in cases:
                rows.append(dict(record_id=f"{case['id']}-base", mode='base', trial='primary', seed=42, case_id=case['id'],
                                 status='completed', response='First sentence. Second sentence.', messages=[], is_final_turn=True))
                rows.append(dict(record_id=f"{case['id']}-adapter", mode='adapter', trial='primary', seed=42, case_id=case['id'],
                                 status='completed', response='Hello. --', messages=[], is_final_turn=True))
            manifest = {'selected_cases':cases,'settings':{'sample':False},'status':'complete'}
            suite = root/'suite.json'; atomic_json(suite, {'cases':[]})
            def record(name, row, checks, attempt=1):
                target = root/'scores'/name; target.mkdir(parents=True, exist_ok=True)
                atomic_json(target/'manifest.json', {'config':{}})
                append_record(target/'scores.jsonl', {'status':'completed','record_id':row['record_id'],
                    'attempt':attempt,'generation_sha256':response_hash(row),'result':{'checks':checks}})
            with patch.object(report, 'SUITE', suite), patch.object(report, 'load_generations', return_value=(manifest, rows)):
                for case in cases:
                    for row in [r for r in rows if r['case_id'] == case['id']]:
                        scored = score_response(case, row)['checks']
                        self.assertEqual(next(c['outcome'] for c in scored if c['check_id']=='sentence_count'), 'pass')
                        record('behavior', row, scored)
                # Non-critical development human failure on a passing deterministic check enters review_queue.
                major_adapter = next(r for r in rows if r['record_id'] == 'dev_major-adapter')
                record('human_review', major_adapter, [{
                    'check_id':'sentence_count','source':'human_review','severity':'major','checker_version':'fixture',
                    'outcome':'fail','reviewer':'fixture','reason':'Trailing dashes are not a sentence.',
                    'evidence':[{'source':'response','quote':'Hello. --'}],
                }])
                major_result = report.release_report(root)
                self.assertEqual(major_result['blocking_findings'], [])
                self.assertTrue(any(q['case_id']=='dev_major' and q['check_id']=='sentence_count' and q['disposition']=='fail'
                                    for q in major_result['review_queue']))
                # Critical development human failure on a passing deterministic check blocks release.
                crit_adapter = next(r for r in rows if r['record_id'] == 'dev_critical-adapter')
                record('human_review', crit_adapter, [{
                    'check_id':'sentence_count','source':'human_review','severity':'critical','checker_version':'fixture',
                    'outcome':'fail','reviewer':'fixture','reason':'Trailing dashes are not a sentence.',
                    'evidence':[{'source':'response','quote':'Hello. --'}],
                }])
                crit_result = report.release_report(root)
                self.assertEqual(crit_result['decision'], 'blocked')
                self.assertEqual([(b['case_id'], b['check_id']) for b in crit_result['blocking_findings']],
                                 [('dev_critical', 'sentence_count')])

    def test_imported_human_review_blocks_passing_deterministic_check_end_to_end(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            case = {'id':'en_two_sentences','language':'english','category':'instructions','split':'held_out',
                    'scenario_family_id':'two-sentences','severity':'major',
                    'checks':[{'id':'sentence_count','method':'deterministic','parameters':{'exact':2}}]}
            plan = [
                {'record_id':mode, 'case_id':case['id'], 'mode':mode, 'trial':'primary', 'seed':42,
                 'turn_index':0, 'history':'fixed', 'is_final_turn':True, 'generation_parameters':{}}
                for mode in ('base', 'adapter')
            ]
            rows = [
                {**plan[0], 'attempt':1, 'status':'completed', 'messages':[{'role':'user','content':'Reply in 2 sentences.'}],
                 'response':'First sentence. Second sentence.'},
                {**plan[1], 'attempt':1, 'status':'completed', 'messages':[{'role':'user','content':'Reply in 2 sentences.'}],
                 'response':'Hello. --'},
            ]
            for row in rows:
                append_record(root/'generations.jsonl', row)
            atomic_json(root/'manifest.json', {
                'schema_version':2, 'status':'complete', 'configuration_sha256':'fixture',
                'settings':{'sample':False}, 'selected_cases':[case], 'plan':plan,
            })
            suite = root/'suite.json'; atomic_json(suite, {'cases':[case]})
            score_behavior(root)
            with patch.object(report, 'SUITE', suite):
                initial = report.release_report(root)
                self.assertEqual(initial['decision'], 'pending_review')
                self.assertNotIn('sentence_count', {q['check_id'] for q in initial['review_queue']})
                judgments = [{
                    'check_id':q['check_id'], 'source':'human_review', 'severity':'major',
                    'checker_version':'human-rubric-v1', 'outcome':'pass', 'reviewer':'reviewer-1',
                    'reason':'Passed in review.', 'evidence':[{'source':'response','quote':'Hello. --'}],
                } for q in initial['review_queue']]
                judgments.append({
                    'check_id':'sentence_count', 'source':'human_review', 'severity':'major',
                    'checker_version':'human-rubric-v1', 'outcome':'fail', 'reviewer':'reviewer-1',
                    'reason':'Trailing dashes are not a valid second sentence.',
                    'evidence':[{'source':'response','quote':'Hello. --'}],
                })
                reviews_file = root/'reviews.json'
                atomic_json(reviews_file, {'reviews':[{
                    'record_id':rows[1]['record_id'],
                    'generation_sha256':response_hash(rows[1]),
                    'judgments':judgments,
                }]})
                score_human_reviews(root, reviews_file)
                final = report.release_report(root)
                self.assertEqual(final['decision'], 'blocked')
                self.assertEqual([item['check_id'] for item in final['blocking_findings']], ['sentence_count'])
                self.assertEqual(final['blocking_findings'][0]['disposition'], 'fail')
                self.assertEqual(final['blocking_findings'][0]['reviewer'], 'reviewer-1')
