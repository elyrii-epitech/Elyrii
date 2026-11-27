import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from elyrii_ai.training import release_report as report
from elyrii_ai.training.run_store import append_record, atomic_json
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
