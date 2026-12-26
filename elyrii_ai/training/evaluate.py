"""Offline-first, resumable evaluation. See docs/evaluation/runs.md.

No API keys, Gemini package, or remote inference services are used. Rubric-based
local judges plug into the durable scoring protocol in #285.
"""
import argparse
from dataclasses import replace
import importlib.metadata
import json
import os
from pathlib import Path
import sys

from .behavior import score_behavior, score_human_reviews
from .generation import GenerationSettings, generate_run
from .generation_worker import generate_isolated
from .hardware import resolve_dtype
from .local_judge import DEFAULT_MODEL, DEFAULT_REVISION, JudgeSettings, score_local
from .preflight import adapter_preflight, Environment, model_preflight, optional_judge_preflight, writable_directory
from .prompt_suite import DEFAULT_PROMPTS_FILE, load_test_prompts
from .run_store import EvaluationError, atomic_json, locked, safe_error
from .scoring import PROXY_MODELS, cache_proxy, proxy_loader, score_saved_run, write_reports


def parser():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--model_path', default=os.getenv('AI_MODEL', 'mistralai/Mistral-7B-Instruct-v0.3'))
    p.add_argument('--adapter_path')
    p.add_argument('--base_only', action='store_true')
    p.add_argument('--paired', action='store_true')
    p.add_argument('--revision')
    p.add_argument('--prompts_file', default=str(DEFAULT_PROMPTS_FILE))
    p.add_argument('--language', choices=['english', 'french', 'both'], default='english')
    p.add_argument('--split', choices=['development', 'held_out', 'all'], default='development')
    p.add_argument('--subset', choices=['all', 'smoke'], default='all')
    p.add_argument('--history', choices=['fixed', 'generated'], default='fixed')
    p.add_argument('--max_new_tokens', type=int, default=256)
    p.add_argument('--seed', type=int, default=42)
    p.add_argument('--sample', action='store_true')
    p.add_argument('--temperature', type=float, default=.7)
    p.add_argument('--top_p', type=float, default=.9)
    p.add_argument('--robustness_seeds', type=int, nargs='*', default=[])
    p.add_argument('--device', choices=['cpu', 'cuda'], default='cuda')
    p.add_argument('--dtype', choices=['auto', 'float32', 'float16', 'bfloat16'], default='auto')
    p.add_argument('--quantization', choices=['none', 'nf4'], default='nf4')
    p.add_argument('--run_dir', help='Explicit generation run directory')
    p.add_argument('--resume', action='store_true')
    p.add_argument('--retry_failed', action='store_true')
    p.add_argument('--max_attempts', type=int, default=3, help='Lifetime per-record cap, including interrupted attempts (1-10)')
    p.add_argument('--judge_saved', '--score_only', dest='judge_saved', help='Score saved responses without a generation model')
    p.add_argument('--report_only', help='Rebuild reports from durable records, without loading any model')
    p.add_argument('--score', choices=['none', 'behavior', 'proxies', 'all'], default=None, help='CPU behavioral checks and/or supplementary classifiers')
    p.add_argument('--human_judgments', help='JSON file of attributed judgments bound to saved response hashes')
    p.add_argument('--generation_only', action='store_true')
    p.add_argument('--preflight_only', action='store_true')
    p.add_argument('--preflight_report', default='elyrii_ai/artifacts/preflight/latest.json')
    p.add_argument('--download_models', action='store_true', help='Explicit cache setup; requires --preflight_only')
    p.add_argument('--cache_dir', help='Hugging Face home; snapshots go in its hub/ child')
    p.add_argument('--temp_dir', help='Temporary-library/fixture directory (sets TMPDIR)')
    p.add_argument('--min_free_gpu_gib', type=float, default=0)
    p.add_argument('--judge', choices=['none', 'local'], default='none')
    p.add_argument('--judge_model', default=DEFAULT_MODEL, help='Used only with --judge local')
    p.add_argument('--judge_revision', default=DEFAULT_REVISION)
    p.add_argument('--judge_dtype', choices=['auto', 'float32', 'float16', 'bfloat16'], default='auto')
    p.add_argument('--judge_quantization', choices=['none', 'nf4'], default='nf4')
    p.add_argument('--judge_context_tokens', type=int, default=8192)
    p.add_argument('--judge_max_new_tokens', type=int, default=4096)
    p.add_argument('--judge_timeout', type=float, default=180)
    p.add_argument('--judge_seed', type=int, default=285)
    p.add_argument('--judge_reverse_fraction', type=float, default=.2)
    p.add_argument('--judge_min_free_gpu_gib', type=float, default=0)
    p.add_argument('--output_file', help='CSV export path; defaults to RUN/results.csv')
    p.add_argument('--summary_file', help='Markdown export path; defaults to RUN/summary.md')
    p.add_argument('--benchmark_name', help='Optional label for exported reports')
    p.add_argument('--no_summary', action='store_true')
    p.add_argument('--response_preview_chars', type=int, default=220)
    p.add_argument('--no_gemini', action='store_true', help='Deprecated compatibility flag: Gemini is never used')
    return p


def validate_export_paths(directory, output_file, summary_file):
    reserved = {'manifest.json', 'generations.jsonl', 'scores.jsonl', '.lock',
                'semantic-preflight.json', 'requested-stages.json', 'run-summary.json', 'behavior-report.json'}
    paths = [Path(output_file) if output_file else directory/'results.csv',
             Path(summary_file) if summary_file else directory/'summary.md']
    if len(paths) == 2 and paths[0].resolve() == paths[1].resolve():
        raise EvaluationError('CSV and Markdown exports require separate paths')
    for path in paths:
        if path.name in reserved or path.resolve().is_relative_to((directory / 'scores').resolve()):
            raise EvaluationError('Report paths cannot overwrite durable records')
        parent = directory.parent if not directory.exists() and path.resolve().is_relative_to(directory.resolve()) else path.parent
        writable_directory(parent)
        if path.exists() and (not path.is_file() or not os.access(path, os.W_OK)):
            raise EvaluationError('Report destination is not a writable file')


def main(argv=None):
    p = parser()
    args = p.parse_args(argv)
    if args.judge == 'local':
        try:
            JudgeSettings(model=args.judge_model, revision=args.judge_revision, device=args.device, dtype=args.judge_dtype, quantization=args.judge_quantization, context_tokens=args.judge_context_tokens, max_new_tokens=args.judge_max_new_tokens, timeout_seconds=args.judge_timeout, seed=args.judge_seed, reverse_fraction=args.judge_reverse_fraction).validate()
        except ValueError as exc:
            p.error(str(exc))
    if args.base_only and (args.adapter_path or args.paired):
        p.error('--base_only conflicts with --adapter_path/--paired')
    if args.paired and not args.adapter_path:
        p.error('--paired requires --adapter_path')
    if args.download_models and not args.preflight_only:
        p.error('--download_models is setup only; use --preflight_only')
    if not 1 <= args.max_attempts <= 10:
        p.error('--max_attempts must be between 1 and 10')
    if args.resume and not args.run_dir:
        p.error('--resume requires --run_dir')
    if args.retry_failed and not (args.resume or args.judge_saved):
        p.error('--retry_failed requires --resume or --judge_saved')
    if args.generation_only and (args.judge == 'local' or args.judge_saved or args.human_judgments or args.score in {'behavior', 'proxies', 'all'}):
        p.error('--generation_only conflicts with scoring')
    if args.judge_saved and (args.resume or args.run_dir):
        p.error('--judge_saved takes its own run directory; do not combine with --run_dir/--resume')
    if args.report_only and (args.judge_saved or args.preflight_only or args.resume):
        p.error('--report_only cannot be combined with another stage')
    if args.response_preview_chars < 4:
        p.error('--response_preview_chars must be at least 4')
    report_options = dict(benchmark_name=args.benchmark_name, no_summary=args.no_summary, preview_chars=args.response_preview_chars)
    environment = Environment(args.cache_dir, args.temp_dir, args.download_models, args.min_free_gpu_gib)
    stage_started = False
    directory = None
    try:
        environment.configure()
        if args.report_only:
            summary = write_reports(args.report_only, args.output_file, args.summary_file, **report_options)
            print(json.dumps(summary, indent=2))
            return 0 if summary['status'] == 'complete' else 1
        score = args.score or ('none' if args.generation_only else 'behavior')
        # Scoring-only/reporting must not require a GPU just to resolve unused generation settings.
        generation_dtype = args.dtype
        if args.judge_saved:
            generation_dtype = 'float32' if args.device == 'cpu' else 'float16'
        elif args.dtype == 'auto':
            generation_dtype = (json.loads((Path(args.run_dir)/'manifest.json').read_text())['settings']['dtype']
                                if args.resume else resolve_dtype('auto', args.device))
        judge_dtype = args.judge_dtype
        settings = GenerationSettings(
            mode='paired' if args.paired else ('adapter' if args.adapter_path else 'base'),
            revision=args.revision, max_new_tokens=args.max_new_tokens, seed=args.seed,
            sample=args.sample, temperature=args.temperature, top_p=args.top_p,
            robustness_seeds=tuple(args.robustness_seeds), history=args.history,
            device=args.device, dtype=generation_dtype, quantization=args.quantization)
        judge_settings = replace(settings, mode='base', revision=args.judge_revision,
                                 dtype=judge_dtype, quantization=args.judge_quantization)
        judge_environment = replace(environment, min_free_gpu_gib=args.judge_min_free_gpu_gib)
        judge_environment.configure()
        if args.preflight_only:
            reports = {'status': 'pending'}
            path = Path(args.preflight_report)
            if path.name in {'manifest.json', 'generations.jsonl', 'scores.jsonl', 'run-summary.json'}:
                raise EvaluationError('Preflight reports cannot overwrite durable run records')
            writable_directory(path.parent)
            atomic_json(path, reports)
            try:
                if not args.judge_saved:
                    from elyrii_ai.prompt.system_prompt import get_language_hints, get_system_prompt
                    settings.validate(args.model_path, args.adapter_path)
                    cases = load_test_prompts(args.prompts_file, args.language, args.split, args.subset)
                    destination = Path(args.run_dir or 'elyrii_ai/artifacts/evaluation/preflight-run')
                    validate_export_paths(destination, args.output_file, args.summary_file)
                    writable_directory(destination.parent)
                    if destination.exists():
                        writable_directory(destination)
                    reports['adapter'] = adapter_preflight(args.adapter_path)
                    reports['generation'] = model_preflight(args.model_path, args.revision, settings,
                                                           environment, cases, get_system_prompt(), get_language_hints())
                if score in {'proxies', 'all'}:
                    reports['proxies'] = {name: str(cache_proxy(name, environment)) for name in PROXY_MODELS}
                reports['semantic_judging'] = optional_judge_preflight(args.judge_model if args.judge == 'local' else None, args.judge_revision,
                                                                      judge_settings, judge_environment, args.judge_context_tokens)
                reports['status'] = 'failed' if reports['semantic_judging']['status'] == 'failed' else 'completed'
            except BaseException as exc:
                reports['status'] = 'failed'
                reports['error'] = safe_error(exc)
                raise
            finally:
                atomic_json(path, reports)
            print(json.dumps(reports, indent=2))
            return 1 if reports['status'] == 'failed' else 0
        if args.judge_saved:
            directory = Path(args.judge_saved)
            validate_export_paths(directory, args.output_file, args.summary_file)
        else:
            from elyrii_ai.prompt.system_prompt import get_language_hints, get_system_prompt
            cases = load_test_prompts(args.prompts_file, args.language, args.split, args.subset)
            directory = Path(args.run_dir or (str(Path(args.output_file).with_suffix('.run')) if args.output_file else f'elyrii_ai/artifacts/evaluation/{settings.mode}-{args.language}'))
            validate_export_paths(directory, args.output_file, args.summary_file)
            generate = generate_isolated if args.judge == 'local' else generate_run
            generate(cases, args.model_path, args.adapter_path, settings, get_system_prompt(),
                         args.prompts_file, directory, resume=args.resume, retry_failed=args.retry_failed,
                         max_attempts=args.max_attempts, environment=environment, language_hints=get_language_hints())
        with locked(directory):
            requested_path = directory / 'requested-stages.json'
            requested = json.loads(requested_path.read_text()) if requested_path.exists() else {}
            requested['scorers'] = sorted(set(requested.get('scorers', [])) | (set(PROXY_MODELS) if score in {'proxies', 'all'} else set()) | ({'behavior'} if score in {'behavior', 'all'} else set()) | ({'human_review'} if args.human_judgments else set()) | ({'local_judge'} if args.judge == 'local' else set()))
            requested['semantic_judging'] = (args.judge == 'local') or requested.get('semantic_judging', False)
            atomic_json(requested_path, requested)
        stage_started = True
        # Generation has returned and released GPU ownership before judge preflight/load.
        if args.human_judgments:
            score_human_reviews(directory, args.human_judgments, retry_failed=args.retry_failed, max_attempts=args.max_attempts)
        if score in {'behavior', 'all'}:
            score_behavior(directory, retry_failed=args.retry_failed, max_attempts=args.max_attempts)
        if score in {'proxies', 'all'}:
            for name, (model, revision) in PROXY_MODELS.items():
                try:
                    transformers_version = importlib.metadata.version('transformers')
                except importlib.metadata.PackageNotFoundError:
                    transformers_version = None
                config = {'model': model, 'revision': revision, 'device': 'cpu',
                          'transformers': transformers_version,
                          'implementation': 'supplementary-proxy-v2'}
                score_saved_run(directory, name, config, lambda name=name: proxy_loader(name, environment),
                                retry_failed=args.retry_failed, max_attempts=args.max_attempts)
        if args.judge == 'local':
            local_settings = JudgeSettings(model=args.judge_model, revision=args.judge_revision,
                device=args.device, dtype=args.judge_dtype, quantization=args.judge_quantization,
                context_tokens=args.judge_context_tokens, max_new_tokens=args.judge_max_new_tokens,
                timeout_seconds=args.judge_timeout, seed=args.judge_seed, reverse_fraction=args.judge_reverse_fraction)
            score_local(directory, local_settings, judge_environment,
                        retry_failed=args.retry_failed, max_attempts=args.max_attempts)
        summary = write_reports(directory, args.output_file, args.summary_file, **report_options)
        print(json.dumps(summary, indent=2))
        return 0 if summary['status'] == 'complete' else 1
    except KeyboardInterrupt:
        if stage_started:
            write_reports(directory, args.output_file, args.summary_file, **report_options)
        print('Interrupted. Durable records retained; resume with the same configuration.', file=sys.stderr)
        return 130
    except Exception as exc:
        if stage_started:
            try:
                write_reports(directory, args.output_file, args.summary_file, **report_options)
            except Exception:
                pass
        print(safe_error(exc), file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
