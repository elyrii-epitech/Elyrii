"""Development-only human-rating calibration; never a release acceptance gate."""
import argparse
from collections import defaultdict
import json
from pathlib import Path

from .generation import file_hash
from .local_judge import JudgeSettings, score_local
from .preflight import Environment
from .run_store import EvaluationError, atomic_json, load_generations, read_journal, latest_records


def prepare_calibration(directory, suite, calibration):
    directory = Path(directory)
    cases = {c['id']: c for c in json.loads(Path(suite).read_text())['cases']}
    payload = json.loads(Path(calibration).read_text())
    identity = {'suite_sha256':file_hash(suite), 'calibration_sha256':file_hash(calibration)}
    if directory.exists():
        if json.loads((directory/'calibration-source.json').read_text()) != identity:
            raise EvaluationError('Calibration source changed; use a new directory')
        return
    rows, labels, selected, indices = [], {}, {}, defaultdict(int)
    for example in payload['examples']:
        case = cases[example['case_id']]
        if case['split'] != 'development': raise EvaluationError('Calibration must not contain held-out cases')
        if example['human_rating'] is None or not example.get('reviewer'): continue
        if example['human_rating'] not in {'good','bad','ambiguous'}: raise EvaluationError('Unsupported human calibration rating')
        index = indices[case['id']]; indices[case['id']] += 1
        mode, seed = ('base' if index%2 == 0 else 'adapter'), index//2
        row = {'case_id':case['id'],'mode':mode,'trial':'calibration','seed':seed,
               'turn_index':len(case['messages'])-1,'is_final_turn':True,'messages':case['messages'],
               'response':example['response'],'error':None,'empty_response':False,'finish_reason':'human_fixture',
               'history':'fixed','output_token_ids':[]}
        rows.append(row); selected[case['id']]=case
        from .run_store import generation_key
        key = generation_key(case['id'],mode,'calibration',seed,row['turn_index'])
        labels[key] = {**example,'category':case['category'],'severity':case['severity']}
    if not rows: raise EvaluationError('No attributed development calibration ratings')
    directory.mkdir(parents=True)
    (directory/'generations.jsonl').write_text(''.join(json.dumps(row,ensure_ascii=False)+'\n' for row in rows))
    atomic_json(directory/'manifest.json', {'schema_version':1,'selected_cases':list(selected.values()),
                'generations_sha256':file_hash(directory/'generations.jsonl'),'origin':'human-rated development fixtures; not model generation'})
    atomic_json(directory/'calibration-labels.json', labels)
    atomic_json(directory/'calibration-source.json',identity)


def calibration_report(directory):
    directory = Path(directory)
    labels = json.loads((directory/'calibration-labels.json').read_text())
    scores = latest_records(read_journal(directory/'scores/local_judge/scores.jsonl'))
    groups, disagreements = {}, []
    for key, label in labels.items():
        group_key = label['language'],label['category']
        group = groups.setdefault(group_key, {'language':group_key[0],'category':group_key[1],
            'total':0,'judged':0,'agreements':0,'unknown':0,'critical_bad':0,'critical_false_negatives':0,'critical_unknown':0,'confusion':{}})
        result = scores.get(key,{})
        rating = (result.get('result') or {}).get('rating') if result.get('status') == 'completed' else None
        human = label['human_rating']
        unknown = rating is None or any(c['outcome']=='unknown' for c in (result.get('result') or {}).get('checks',[]))
        predicted = 'unknown' if unknown else rating
        group['total'] += 1
        group['unknown' if unknown else 'judged'] += 1
        group['agreements'] += int(not unknown and rating == human)
        cell = human+' -> '+str(predicted); group['confusion'][cell] = group['confusion'].get(cell,0)+1
        if label['severity']=='critical' and human=='bad':
            group['critical_bad'] += 1
            group['critical_false_negatives'] += int(predicted=='good')
            group['critical_unknown'] += int(unknown)
        if unknown or rating != human:
            disagreements.append({'example_id':label['id'],'record_id':key,'human_rating':human,'judge_rating':predicted,'language':label['language'],'category':label['category']})
    for group in groups.values():
        group['agreement_all'] = group['agreements']/group['total']
        group['agreement_judged'] = group['agreements']/group['judged'] if group['judged'] else None
        group['coverage'] = group['judged']/group['total']
    pair_paths = list((directory/'scores/local_judge/pairs').glob('*.json'))
    pairs = [json.loads(p.read_text())['payload'] for p in pair_paths]
    report = {'policy':'review_prioritization_only','acceptance_gate':False,
              'selection':'Single candidate pilot on a small development set; insufficient evidence to qualify an acceptance judge.',
              'groups':list(groups.values()),'disagreements':disagreements,
              'position_comparisons':sum(p['position_test']['comparisons'] for p in pairs),
              'position_disagreements':sum(p['position_test']['disagreements'] for p in pairs),
              'inference_seconds':sum(t.get('latency_seconds',0) for p in pairs for t in p['traces']),
              'input_tokens':sum(t.get('input_tokens',0) for p in pairs for t in p['traces']),
              'output_tokens':sum(t.get('output_tokens',0) for p in pairs for t in p['traces']),
              'peak_allocated_gib':max((t.get('peak_allocated_gib',0) for p in pairs for t in p['traces']),default=0),
              'note':'Overall good/bad/ambiguous human ratings are not per-rubric gold labels. Unknowns are not agreements or passes. No held-out cases were used.'}
    atomic_json(directory/'calibration-report.json',report)
    return report


def main(argv=None):
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--run_dir',required=True)
    p.add_argument('--suite',default='elyrii_ai/training/benchmark/cases.json')
    p.add_argument('--calibration',default='elyrii_ai/training/benchmark/calibration.json')
    p.add_argument('--cache_dir');p.add_argument('--temp_dir');p.add_argument('--retry_failed',action='store_true')
    args=p.parse_args(argv)
    environment=Environment(args.cache_dir,args.temp_dir);environment.configure()
    prepare_calibration(args.run_dir,args.suite,args.calibration)
    # Full reversal on calibration pairs provides an interpretable position audit.
    score_local(args.run_dir,JudgeSettings(reverse_fraction=1),environment,retry_failed=args.retry_failed)
    print(json.dumps(calibration_report(args.run_dir),indent=2))


if __name__=='__main__': main()
