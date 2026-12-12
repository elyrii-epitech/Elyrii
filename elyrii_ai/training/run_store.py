"""Atomic checkpoints and checksummed, append-only evaluation journals (stdlib only)."""
from contextlib import contextmanager
from collections import Counter
import hashlib
import json
import os
from pathlib import Path


CONFIGURATION_FIELDS = ('settings', 'model', 'adapter', 'local_base', 'packages', 'python',
                        'implementation_sha256', 'system_prompt_sha256', 'prompt_suite_sha256',
                        'selected_cases', 'max_attempts')


class EvaluationError(ValueError):
    """An actionable, credential-free diagnostic authored by this evaluator."""


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), ensure_ascii=False, allow_nan=False)


def fingerprint(value):
    return hashlib.sha256(canonical(value).encode()).hexdigest()


def safe_error(exc):
    """Do not persist exception bodies: SDK errors can contain tokens/URLs/prompts."""
    if isinstance(exc, KeyboardInterrupt):
        return 'Interrupted by user'
    if isinstance(exc, EvaluationError):
        return str(exc)
    name = type(exc).__name__
    if 'OutOfMemory' in name:
        return 'Out of memory; free device memory or use a new run with a smaller budget'
    return f'{name}: stage failed; inspect configuration and preflight (exception text omitted)'


def sync_directory(path):
    fd = os.open(path, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def atomic_json(path, value):
    path = Path(path)
    # A sibling is required for atomic replacement, including across mount points.
    pending = path.with_name(path.name + '.pending')
    with pending.open('w', encoding='utf-8') as stream:
        stream.write(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + '\n')
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(pending, path)
    sync_directory(path.parent)


@contextmanager
def locked(directory):
    """POSIX advisory lock; the inode stays in place so contenders cannot split it."""
    import fcntl
    with (Path(directory) / '.lock').open('a') as stream:
        try:
            fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise EvaluationError('Run is already in use by another process') from None
        try:
            yield
        finally:
            fcntl.flock(stream, fcntl.LOCK_UN)


def append_record(path, record):
    record = {**record, 'record_sha256': fingerprint(record)}
    with Path(path).open('a', encoding='utf-8') as stream:
        stream.write(canonical(record) + '\n')
        stream.flush()
        os.fsync(stream.fileno())
    return record


def read_journal(path, repair=False):
    """Only an unterminated final write is recoverable. Interior corruption fails."""
    path = Path(path)
    if not path.exists():
        return []
    records = []
    good_end = 0
    with path.open('rb') as stream:
        for line in stream:
            if not line.endswith(b'\n'):
                if not repair:
                    raise EvaluationError('Interrupted trailing journal write; resume to recover')
                # Preserve the discarded bytes for forensic review, never overwrite.
                recovery = path.with_name(path.name + '.tail-' + hashlib.sha256(line).hexdigest()[:16])
                if not recovery.exists():
                    with recovery.open('xb') as target:
                        target.write(line)
                        target.flush()
                        os.fsync(target.fileno())
                break
            try:
                record = json.loads(line)
                checksum = record.pop('record_sha256')
                if checksum != fingerprint(record):
                    raise EvaluationError('checksum mismatch')
                record['record_sha256'] = checksum
            except (ValueError, KeyError, TypeError, UnicodeError):
                raise EvaluationError('Corrupt committed journal record; refusing recovery') from None
            records.append(record)
            good_end = stream.tell()
    if repair and path.stat().st_size != good_end:
        with path.open('r+b') as stream:
            stream.truncate(good_end)
            stream.flush()
            os.fsync(stream.fileno())
    return records


def latest_records(records, planned=None):
    latest = {}
    for row in records:
        key = row['record_id']
        if planned is not None and key not in planned:
            raise EvaluationError('Journal contains an unplanned record')
        if key in latest and row['attempt'] <= latest[key]['attempt']:
            raise EvaluationError('Duplicate or out-of-order journal attempt')
        if row.get('status') not in {'completed', 'failed', 'skipped'}:
            raise EvaluationError('Invalid record status')
        latest[key] = row
    return latest


def generation_key(case_id, mode, trial, seed, turn):
    return fingerprint([case_id, mode, trial, seed, turn])


def generation_plan(cases, settings):
    modes = ('base', 'adapter') if settings.mode == 'paired' else (settings.mode,)
    trials = [('primary', settings.seed, settings.parameters())]
    trials += [('robustness', seed, settings.parameters(True)) for seed in settings.robustness_seeds]
    plan = []
    for case in cases:
        for trial, seed, parameters in trials:
            for mode in modes:
                turns = [len(case['messages']) - 1] if settings.history == 'fixed' else range(0, len(case['messages']), 2)
                for turn in turns:
                    plan.append({'record_id': generation_key(case['id'], mode, trial, seed, turn),
                                 'case_id': case['id'], 'mode': mode, 'trial': trial, 'seed': seed,
                                 'turn_index': turn, 'history': settings.history,
                                 'is_final_turn': turn == len(case['messages']) - 1,
                                 'generation_parameters': parameters})
    return plan


def stage_status(plan, latest):
    counts = Counter(latest[key]['status'] if key in latest else 'pending' for key in plan)
    state = 'pending' if counts['pending'] else ('failed' if counts['failed'] or counts['skipped'] else 'completed')
    return {'status': state, 'counts': {s: counts[s] for s in ('pending', 'completed', 'failed', 'skipped')}}


class RunStore:
    """Caller holds locked(directory) for the whole stage, including model use."""
    def __init__(self, directory, manifest, resume=False):
        self.directory = Path(directory)
        self.path = self.directory / 'manifest.json'
        self.journal = self.directory / 'generations.jsonl'
        if resume:
            old = json.loads(self.path.read_text())
            if old.get('schema_version') != 2:
                raise EvaluationError('Only schema-v2 generation runs can resume; v1 remains readable for scoring')
            if fingerprint({k: old[k] for k in CONFIGURATION_FIELDS}) != old['configuration_sha256']:
                raise EvaluationError('Resume manifest integrity mismatch')
            if old['configuration_sha256'] != manifest['configuration_sha256']:
                raise EvaluationError('Resume configuration mismatch: use the original inputs/environment or a new run directory')
            if old['plan'] != manifest['plan']:
                raise EvaluationError('Resume plan integrity mismatch')
            self.manifest = old
        else:
            self.manifest = manifest
            atomic_json(self.path, manifest)
        self.plan = {r['record_id']: r for r in self.manifest['plan']}
        self.latest = latest_records(read_journal(self.journal, repair=resume), self.plan)
        # Verify rows against the immutable plan, not just their checksums.
        for key, row in self.latest.items():
            if any(row.get(k) != v for k, v in self.plan[key].items()):
                raise EvaluationError('Journal record disagrees with the generation plan')
        self.manifest.setdefault('attempts', {})
        self.checkpoint()

    def eligible(self, key, retry_failed):
        row = self.latest.get(key)
        if row and row['status'] == 'completed':
            return False
        if row and row['status'] == 'failed' and not retry_failed:
            return False
        return True

    def attempt(self, key):
        attempts = self.manifest['attempts']
        count = max(attempts.get(key, 0), self.latest.get(key, {}).get('attempt', 0))
        if count >= self.manifest['max_attempts']:
            return None
        attempts[key] = count + 1
        self.checkpoint()
        return count + 1

    def put(self, row):
        key = row['record_id']
        previous = self.latest.get(key)
        if previous and row['attempt'] <= previous['attempt']:
            raise EvaluationError('Attempt already recorded')
        self.latest[key] = append_record(self.journal, row)
        self.checkpoint()

    def checkpoint(self):
        stage = stage_status(self.plan, self.latest)
        if self.manifest.get('stage_error') and stage['counts']['pending']:
            stage.update(status='failed', error=self.manifest['stage_error'])
        self.manifest['stages'] = {'generation': stage, 'scoring': {'status': 'skipped'},
                                   'semantic_judging': {'status': 'skipped'}}
        self.manifest['status'] = 'complete' if stage['status'] == 'completed' else 'partial'
        self.manifest['quality_status'] = 'unassessed'
        self.manifest['record_count'] = len(self.latest)
        if self.journal.exists():
            self.manifest['generations_sha256'] = hashlib.sha256(self.journal.read_bytes()).hexdigest()
        atomic_json(self.path, self.manifest)


def load_generations(directory):
    """Read a stable snapshot under the caller's lock; supports historical v1."""
    directory = Path(directory)
    manifest = json.loads((directory / 'manifest.json').read_text())
    path = directory / 'generations.jsonl'
    if manifest['schema_version'] == 1:
        if hashlib.sha256(path.read_bytes()).hexdigest() != manifest.get('generations_sha256'):
            raise EvaluationError('Legacy generation artifact hash mismatch')
        rows = [json.loads(line) for line in path.read_text().splitlines()]
        for row in rows:
            row['record_id'] = generation_key(row['case_id'], row['mode'], row['trial'], row['seed'], row['turn_index'])
            row['status'] = 'failed' if row['error'] or row['empty_response'] else 'completed'
        return manifest, rows
    if manifest['schema_version'] != 2:
        raise EvaluationError('Unsupported run schema')
    plan = {r['record_id']: r for r in manifest['plan']}
    latest = latest_records(read_journal(path), plan)
    rows = []
    for key, item in plan.items():
        row = latest.get(key, {**item, 'status': 'pending', 'response': ''})
        if any(row.get(k) != v for k, v in item.items()):
            raise EvaluationError('Journal record disagrees with generation plan')
        rows.append(row)
    return manifest, rows
