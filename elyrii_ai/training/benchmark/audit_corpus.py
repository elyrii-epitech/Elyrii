"""Audit local raw corpora and current formatter outputs against evaluation text.

Requires the training environment (including pyarrow). Does not download models,
modify the corpus, or infer which source rows were actually used by a checkpoint.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path

from .overlap import normalize
from .build import ROOT


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def trigrams(words):
    return {tuple(words[i:i+3]) for i in range(len(words)-2)}


def raw_strings(value, location='row'):
    if isinstance(value,str):
        if value.strip(): yield location,value
    elif isinstance(value,dict):
        for key,item in value.items(): yield from raw_strings(item,location+'.'+key)
    elif isinstance(value,list):
        for i,item in enumerate(value): yield from raw_strings(item,f'{location}[{i}]')


def targets():
    result=[]
    def add(id,split,kind,text):
        words=normalize(text).split()
        if words: result.append({'id':id,'split':split,'kind':kind,'text':text,'words':words,'grams':trigrams(words)})
    for case in json.loads((ROOT/'cases.json').read_text())['cases']:
        for i,message in enumerate(case['messages']):
            add(case['id'],case['split'],f"message_{i}_{message['role']}",message['content'])
        if len(case['messages'])>1:
            add(case['id'],case['split'],'full_conversation','\n'.join(m['content'] for m in case['messages']))
    for example in json.loads((ROOT/'calibration.json').read_text())['examples']:
        add(example['id'],'development','calibration_original',example['response'])
        if example.get('suggested_response'):
            add(example['id'],'development','calibration_suggestion',example['suggested_response'])
    return result


class Matcher:
    def __init__(self, queries):
        self.queries=queries
        self.index=defaultdict(set)
        self.exact=defaultdict(set)
        for i,q in enumerate(queries):
            self.exact[' '.join(q['words'])].add(i)
            for gram in q['grams']: self.index[gram].add(i)

    def match(self,text):
        normalized=normalize(text)
        if not normalized: return []
        words=normalized.split(); grams=trigrams(words)
        shared=Counter(i for g in grams for i in self.index.get(g,()))
        candidates=set(shared)|self.exact.get(normalized,set())
        hits=[]
        for i in sorted(candidates):
            q=self.queries[i]; common=shared[i]
            union=len(grams)+len(q['grams'])-common
            jaccard=common/union if union else 0
            coverage=common/len(q['grams']) if q['grams'] else 0
            exact=normalized==' '.join(q['words'])
            contained=len(q['words'])>=8 and (' '+' '.join(q['words'])+' ') in (' '+normalized+' ')
            near=len(q['words'])>=8 and (jaccard>=.75 or coverage>=.9)
            if exact or contained or near:
                hits.append({'target_id':q['id'],'split':q['split'],'kind':q['kind'],
                    'target_text':q['text'],'target_word_count':len(q['words']),
                    'short_generic_candidate':len(q['words'])<8,
                    'exact':exact,'contiguous_containment':contained,
                    'trigram_jaccard':round(jaccard,4),'target_trigram_coverage':round(coverage,4)})
        return hits


def audit(corpus):
    import pyarrow.parquet as pq
    from elyrii_ai.training.prepare_data import format_empathetic_dialogues, format_esconv
    from elyrii_ai.training.preprocessing import prepare_source, filter_english
    queries=targets();matcher=Matcher(queries);findings=[];sources=[];issues=[]
    specs=[('Jithendra-k_EmpatheticDialogues/train-00000-of-00001.parquet',format_empathetic_dialogues),
           ('giliit_esconv/train-00000-of-00001.parquet',format_esconv),
           ('SahandSab_EmoBench/EA.jsonl',None),('SahandSab_EmoBench/EU.jsonl',None)]
    for relative,formatter in specs:
        source={'Jithendra-k_EmpatheticDialogues':'empathetic_dialogues','giliit_esconv':'esconv'}.get(relative.split('/')[0], 'emobench_ea' if relative.endswith('EA.jsonl') else 'emobench_eu')
        path=corpus/relative
        rows=pq.read_table(path).to_pylist() if path.suffix=='.parquet' else [json.loads(l) for l in path.read_text().splitlines() if l.strip()]
        stats={'path':relative,'sha256':digest(path),'rows':len(rows),'eligible_rows':0,'filtered_rows':0,'rejected_rows':0,'raw_text_fields':0,'formatted_turns':0,'empty_formatted_assistant_turns':0,'languages':dict(Counter(str(r.get('language','unspecified')) for r in rows))}
        for row_index,row in enumerate(rows):
            eligible=not source.startswith('emobench_') or filter_english(row)
            stats['eligible_rows' if eligible else 'filtered_rows']+=1
            texts=[('raw',field,text) for field,text in raw_strings(row)]
            stats['raw_text_fields']+=len(texts)
            if eligible:
                accepted, row_report=prepare_source([row], source=source, formatter=formatter)
                stats['rejected_rows']+=row_report['rejected_rows']
                for example in accepted:
                    messages=example['messages']
                    task=example['task']
                    for i,message in enumerate(messages):
                        stats['formatted_turns']+=1
                        if message['role']=='assistant' and not message['content'].strip(): stats['empty_formatted_assistant_turns']+=1
                        texts.append(('formatted',f"{task}.messages[{i}].{message['role']}",message['content']))
                    texts.append(('formatted',f'{task}.full_conversation','\n'.join(m['content'] for m in messages)))
            for representation,field,text in texts:
                for match in matcher.match(text):
                    findings.append(dict(match,source=relative,row_index=row_index,field=field,representation=representation,eligible_for_current_pipeline=eligible))
        if stats['empty_formatted_assistant_turns']:
            issues.append({'source':relative,'issue':'Current formatter produces empty assistant targets','count':stats['empty_formatted_assistant_turns']})
        sources.append(stats)
        print(json.dumps(stats),flush=True)
    return {
        'audit_date':'2026-11-25','training_status':'audited_local_raw_and_current_formatted_text',
        'suite_sha256':digest(ROOT/'cases.json'),'calibration_sha256':digest(ROOT/'calibration.json'),
        'formatter_sha256':digest(ROOT.parent/'prepare_data.py'),'contracts_sha256':digest(ROOT.parent/'preprocessing.py'),'audit_script_sha256':digest(Path(__file__)),
        'target_count':len(queries),'source_files':sources,'preprocessing_observations':issues,
        'method':{'normalization':'Unicode NFKC, casefold, Unicode word extraction','exact':'All target lengths; short matches flagged separately',
            'near':'For targets >=8 words, word-trigram Jaccard >=0.75 OR target-trigram coverage >=0.90',
            'containment':'Normalized contiguous target of >=8 words inside a source field, formatted turn, or complete formatted conversation',
            'scope':'Every fixed benchmark message and multi-turn conversation; original and approved suggested calibration answers. Raw fields from all rows, plus formatted turns/conversations for rows admitted by current preprocessing. Shared system prompt and chat-template tokens excluded.'},
        'limitations':['Lexical screening cannot establish semantic or cross-language independence.',
            'Short generic matches are not by themselves evidence of benchmark leakage.',
            'Target-trigram coverage may match grams dispersed through long conversations; review candidates manually.',
            'Raw local sources and current preprocessing do not prove what final_lora was trained on; original processed data, split indices and run provenance were not supplied.',
            'No model inference, remote judge or training data modification performed.'],
        'summary':{'findings':len(findings),'short_findings':sum(f['short_generic_candidate'] for f in findings),
            'nonshort_findings':sum(not f['short_generic_candidate'] for f in findings),
            'held_out_findings':sum(f['split']=='held_out' for f in findings),
            'distinct_targets_with_findings':len({(f['target_id'],f['kind']) for f in findings})},
        'findings':findings,
    }


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--corpus',type=Path,default=Path('datasets'))
    parser.add_argument('--output',type=Path,default=ROOT.parents[1]/'artifacts'/'audits'/'corpus-overlap.json')
    args=parser.parse_args();report=audit(args.corpus)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(report['summary'],indent=2))

if __name__=='__main__': main()
