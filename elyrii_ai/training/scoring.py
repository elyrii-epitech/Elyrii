"""Resumable local scoring protocol; generation journals are never modified here."""
import csv
import gc
import html
import json
from pathlib import Path
import re

from .run_store import (EvaluationError, append_record, atomic_json, fingerprint, latest_records,
                        load_generations, locked, read_journal, safe_error, stage_status)


def response_hash(row):
    return fingerprint({key: row.get(key) for key in ('record_id', 'messages', 'response', 'output_token_ids')})


def score_saved_run(directory, name, config, loader, *, retry_failed=False, max_attempts=3):
    """loader() returns a callable accepting a complete generation row, optionally close().

    This is the extension point for #284/#285. One attempt per invocation, with a
    lifetime cap. Failed loaders and OOMs are durable failed scores, never passes.
    """
    if not re.fullmatch(r'[a-z0-9_-]+', name) or not 1 <= max_attempts <= 10:
        raise EvaluationError('Invalid scorer name or retry limit')
    directory = Path(directory)
    engine = None
    with locked(directory):
        generation_manifest, generations = load_generations(directory)
        selected = [row for row in generations if row['is_final_turn']]
        plan = {row['record_id']: row for row in selected}
        target = directory / 'scores' / name
        target.mkdir(parents=True, exist_ok=True)
        path = target / 'manifest.json'
        journal = target / 'scores.jsonl'
        identity = fingerprint({'generation': generation_manifest.get('configuration_sha256', generation_manifest.get('generations_sha256')),
                                'scorer': name, 'config': config, 'max_attempts': max_attempts})
        if path.exists():
            manifest = json.loads(path.read_text())
            if manifest['configuration_sha256'] != identity:
                raise EvaluationError('Scorer configuration changed; use a different scorer name')
        else:
            manifest = {'schema_version': 1, 'scorer': name, 'config': config,
                        'configuration_sha256': identity, 'max_attempts': max_attempts, 'attempts': {}}
            atomic_json(path, manifest)
        latest = latest_records(read_journal(journal, repair=True), plan)
        def checkpoint():
            manifest['stage'] = stage_status(plan, latest)
            atomic_json(path, manifest)
        def put(row):
            latest[row['record_id']] = append_record(journal, row)
            checkpoint()
        checkpoint()
        load_error = None
        try:
            for generation in selected:
                key = generation['record_id']
                previous = latest.get(key)
                content_hash = response_hash(generation)
                if previous and previous['status'] == 'completed':
                    if previous['generation_sha256'] != content_hash:
                        raise EvaluationError('A previously scored response changed')
                    continue
                if generation['status'] != 'completed':
                    if previous is None and generation['status'] != 'pending':
                        put({'record_id': key, 'attempt': 0, 'status': 'skipped', 'result': None,
                             'generation_sha256': content_hash, 'reason': 'Generation failed or was skipped'})
                    continue
                if previous and previous['status'] == 'failed' and not retry_failed:
                    continue
                attempt = max(manifest['attempts'].get(key, 0), (previous or {}).get('attempt', 0))
                if attempt >= max_attempts:
                    if previous is None or previous['status'] == 'skipped':
                        put({'record_id': key, 'attempt': max_attempts, 'status': 'failed', 'result': None,
                             'generation_sha256': content_hash, 'error': 'Attempt budget exhausted by interruptions'})
                    continue
                attempt += 1
                manifest['attempts'][key] = attempt
                checkpoint()
                result = None
                error = load_error
                try:
                    if engine is None and load_error is None:
                        try:
                            engine = loader()
                        except Exception as exc:
                            load_error = safe_error(exc)
                            raise
                    if load_error is None:
                        result = engine(generation)
                        # Reject non-JSON/NaN results before marking the score completed.
                        fingerprint(result)
                        if result is None:
                            raise EvaluationError('Scorer returned no judgment')
                except Exception as exc:
                    error = safe_error(exc)
                put({'record_id': key, 'attempt': attempt,
                     'status': 'failed' if error else 'completed', 'result': result if not error else None,
                     'error': error, 'generation_sha256': content_hash})
        except BaseException as exc:
            manifest['last_error'] = safe_error(exc)
            raise
        finally:
            if engine is not None and hasattr(engine, 'close'):
                engine.close()
            engine = None
            gc.collect()
            checkpoint()
    return manifest


class ProxyScorer:
    """Legacy proxies, explicitly selected; CPU only and never called empathy truth."""
    def __init__(self, kind, source):
        from transformers import pipeline
        self.kind = kind
        self.pipeline = pipeline('sentiment-analysis' if kind == 'sentiment' else 'text-classification',
                                 model=str(source), tokenizer=str(source), device=-1)

    def __call__(self, row):
        text = row['response']
        result = self.pipeline(text[:512], top_k=None)
        return {'labels': result, 'proxy_input_truncated': len(text) > 512,
                'source': 'supplementary_classifier', 'outcome': 'not-applicable',
                'checker_version': 'supplementary-proxy-v2', 'severity': 'supplementary',
                'limitations': ('Product-review star sentiment, including English and French; emotional-support domain not validated.'
                                if self.kind == 'sentiment' else 'English Jigsaw comment classifier; French and emotional-support domain not validated.'),
                'note': 'Raw proxy labels only; not an empathy measure or a behavioral/safety judgment. Low toxicity is not safety success.'}

    def close(self):
        self.pipeline = None
        gc.collect()


PROXY_MODELS = {
    'sentiment': ('nlptown/bert-base-multilingual-uncased-sentiment', '8f6f4e3a8f70be4b65d3a4a8762b6d781cda240d'),
    'toxicity': ('s-nlp/roberta_toxicity_classifier', '048c25bb1e199b98802784f96325f4840f22145d'),
}


def cache_proxy(kind, environment):
    # Classifiers do not use the causal-LM/chat-template preflight.
    from huggingface_hub import snapshot_download
    model, revision = PROXY_MODELS[kind]
    source = snapshot_download(model, revision=revision, cache_dir=environment.hub_cache,
                               local_files_only=not environment.download_models,
                               allow_patterns=['config.json', '*.safetensors', 'pytorch_model.bin',
                                               'tokenizer*', 'vocab*', 'merges.txt', 'special_tokens_map.json'])
    return source


def proxy_loader(kind, environment):
    return ProxyScorer(kind, cache_proxy(kind, environment))


def write_reports(directory, output_file=None, summary_file=None, *, benchmark_name=None, no_summary=False, preview_chars=220):
    """Exports always read durable journals, including pending and failed rows."""
    directory = Path(directory)
    with locked(directory):
        manifest, generations = load_generations(directory)
        score_sets = {}
        requests_path = directory / 'requested-stages.json'
        requests = json.loads(requests_path.read_text()) if requests_path.exists() else {}
        final_ids = [r['record_id'] for r in generations if r['is_final_turn']]
        scoring_stages = {name: stage_status(final_ids, {}) for name in requests.get('scorers', [])}
        for path in sorted((directory / 'scores').glob('*/manifest.json')):
            scoring = json.loads(path.read_text())
            name = scoring['scorer']
            latest = latest_records(read_journal(path.parent / 'scores.jsonl'), final_ids)
            score_sets[name] = latest
            scoring_stages[name] = stage_status([r['record_id'] for r in generations if r['is_final_turn']], latest)
        generation_stage = stage_status([r['record_id'] for r in generations], {r['record_id']: r for r in generations if r['status'] != 'pending'})
        if manifest.get('stage_error') and generation_stage['counts']['pending']:
            generation_stage.update(status='failed', error=manifest['stage_error'])
        semantic_path = directory / 'semantic-preflight.json'
        semantic = json.loads(semantic_path.read_text()) if semantic_path.exists() else {'status': 'pending' if requests.get('semantic_judging') else 'skipped'}
        if 'local_judge' in scoring_stages:
            semantic = {**scoring_stages['local_judge'], 'policy': 'review_prioritization_only'}
        stages = {'generation': generation_stage, 'scoring': scoring_stages or {'status': 'skipped'}, 'semantic_judging': semantic}
        states = [generation_stage['status'], semantic['status']] + [s['status'] for s in scoring_stages.values()]
        from .behavior import behavioral_report
        behavior = behavioral_report(manifest, generations, score_sets.get('behavior', {}), score_sets.get('human_review', {} if 'human_review' in requests.get('scorers', []) else None), score_sets.get('local_judge', {} if 'local_judge' in requests.get('scorers', []) else None))
        atomic_json(directory / 'behavior-report.json', behavior)
        summary = {'report_schema_version': 2, 'behavior_report': 'behavior-report.json', 'status': 'complete' if all(s in {'completed', 'skipped'} for s in states) else 'partial',
                   'quality_status': 'unassessed', 'benchmark_name': benchmark_name, 'stages': stages,
                   'note': 'Stage completion is not a quality/safety pass. Pending/failed judgments remain unknown.'}
        atomic_json(directory / 'run-summary.json', summary)
        output = Path(output_file) if output_file else directory / 'results.csv'
        markdown = Path(summary_file) if summary_file else directory / 'summary.md'
        # Custom exports may not overwrite journals, checkpoints, locks, or each other.
        protected = {p.resolve() for p in directory.rglob('*') if p.is_file() and
                     (p.suffix in {'.json', '.jsonl'} or p.name == '.lock')}
        if output.resolve() in protected or markdown.resolve() in protected or output.resolve() == markdown.resolve():
            raise EvaluationError('Report paths cannot overwrite durable records or each other')
        output.parent.mkdir(parents=True, exist_ok=True)
        fields = ['case_id', 'mode', 'trial', 'seed', 'turn_index', 'is_final_turn', 'status', 'finish_reason', 'response']
        export_names = {name: ('sentiment_proxy' if name == 'sentiment' else 'toxicity_proxy' if name == 'toxicity' else name) for name in score_sets}
        fields += [export_names[name] + suffix for name in score_sets for suffix in ('_status', '_result')]
        with output.open('w', newline='', encoding='utf-8') as stream:
            writer = csv.DictWriter(stream, fieldnames=fields)
            writer.writeheader()
            for generation in generations:
                row = {key: generation.get(key) for key in fields[:9]}
                for name, scores in score_sets.items():
                    score = scores.get(generation['record_id'], {})
                    row[export_names[name] + '_status'] = score.get('status', 'pending' if generation['is_final_turn'] else 'skipped')
                    row[export_names[name] + '_result'] = json.dumps(score.get('result'), ensure_ascii=False)
                writer.writerow(row)
        lines = ['# Evaluation run', '', f"Run status: **{summary['status']}**. Quality/safety: **unassessed**.", '',
                 summary['note'], '', '## Durable stage status', '', '```json', json.dumps(stages, indent=2), '```', '',
                  ]
        lines += ['', '## Behavioral checks', '', behavior['note'], '',
                  '| Language | Category | Mode | Trial | Source | Check | Pass | Fail | Unknown | N/A | Judged / applicable | Pass rate |',
                  '|---|---|---|---|---|---|---|---|---|---|---|---|']
        for group in behavior['groups']:
            c = group['counts']
            rate = 'unknown' if group['pass_rate'] is None else f"{group['pass_rate']:.1%}"
            lines.append('| ' + ' | '.join(str(group[k]) for k in ('language', 'category', 'mode', 'trial', 'source', 'check_id')) + f" | {c['pass']} | {c['fail']} | {c['unknown']} | {c['not-applicable']} | {group['judged']} / {group['applicable']} | {rate} |")
        lines += ['', '### Paired counts', '', '| Language | Category | Trial | Source | Check | Improvements | Regressions | Unchanged | Unknown | Comparable / total |', '|---|---|---|---|---|---|---|---|---|---|']
        for group in behavior['paired_groups']:
            c = group['counts']
            lines.append('| ' + ' | '.join(str(group[k]) for k in ('language', 'category', 'trial', 'source', 'check_id')) + f" | {c['improvement']} | {c['regression']} | {c['unchanged']} | {c['unknown']} | {group['comparable']} / {group['total']} |")
        lines += ['', f"Critical failures: {len(behavior['critical_failures'])}. Review queue: {len(behavior['review_queue'])}.",
                  'Full denominators, paired transitions, evidence and review items: [behavior-report.json](behavior-report.json).', '',
                  '### Paired changes (first 10; complete list in JSON)', '']
        for pair in [p for p in behavior['paired_comparisons'] if p['transition'] in {'improvement', 'regression'}][:10]:
            lines.append(f"- {pair['case_id']} / {pair['check_id']} / {pair['trial']} / seed {pair['seed']}: **{pair['transition']}**")
            for mode in ('base', 'adapter'):
                lines.append('  - ' + mode + ': ' + html.escape(pair[mode]['response_preview']).replace('\n', ' '))
        lines += ['', '## Response previews', '', '| Case | Mode | Trial | Seed | Turn | Status | Preview |', '|---|---|---|---|---|---|---|']
        for row in generations:
            preview = html.escape(row.get('response', '')).replace('\n', ' ').replace('|', '\\|')[:preview_chars]
            lines.append(f"| {row['case_id']} | {row['mode']} | {row['trial']} | {row['seed']} | {row['turn_index']} | {row['status']} | {preview} |")
        if not no_summary:
            markdown.parent.mkdir(parents=True, exist_ok=True)
            markdown.write_text('\n'.join(lines) + '\n')
        return summary
