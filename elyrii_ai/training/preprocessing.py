"""Source-specific, dependency-free preprocessing contracts for training data."""
import math
import random
from collections import Counter


class InvalidExample(ValueError):
    """A bounded reason code, never raw source content."""


def required_text(row, key):
    value = row.get(key)
    if not isinstance(value, str) or not value.strip():
        raise InvalidExample('missing_or_blank_' + key)
    return value


def validate_training_messages(messages):
    if not isinstance(messages, list) or not messages:
        raise InvalidExample('missing_messages')
    assistants = 0
    for index, message in enumerate(messages):
        if not isinstance(message, dict):
            raise InvalidExample('invalid_message')
        if message.get('role') != ('user' if index % 2 == 0 else 'assistant'):
            raise InvalidExample('invalid_role_order')
        if not isinstance(message.get('content'), str) or not message['content'].strip():
            raise InvalidExample('blank_message')
        assistants += message['role'] == 'assistant'
    if not assistants:
        raise InvalidExample('no_assistant_target')


def filter_english(example):
    # Retain the existing semantics: missing language is included, other values
    # are included only when exactly 'en'. No implicit translation.
    return 'language' not in example or example['language'] == 'en'


def format_emobench(example, *, task):
    """Render one explicitly selected EA/EU task; no schema guessing."""
    fields = {
        'ea_action': ('choices', 'label'),
        'eu_emotion': ('emotion_choices', 'emotion_label'),
        'eu_cause': ('cause_choices', 'cause_label'),
    }
    if task not in fields:
        raise InvalidExample('unsupported_emobench_task')
    choices_key, label_key = fields[task]
    scenario = required_text(example, 'scenario')
    choices = example.get(choices_key)
    if not isinstance(choices, list) or len(choices) < 2 or any(
        not isinstance(choice, str) or not choice.strip() for choice in choices
    ):
        raise InvalidExample('invalid_' + choices_key)
    if len({choice.strip() for choice in choices}) != len(choices):
        raise InvalidExample('duplicate_' + choices_key)
    label = required_text(example, label_key)
    if label not in choices:
        raise InvalidExample(label_key + '_not_in_choices')
    if task == 'ea_action':
        question = 'What is the best course of action among the following choices?'
    else:
        subject = required_text(example, 'subject')
        question = (
            f'Which emotion does {subject} feel in this scenario? Choose from the following choices:'
            if task == 'eu_emotion' else
            f'What best explains {subject}\'s emotion in this scenario? Choose from the following choices:'
        )
    messages = [
        {'role': 'user', 'content': f'Scenario: {scenario}\n\n{question}\n' + '\n'.join(f'- {c}' for c in choices)},
        {'role': 'assistant', 'content': label},
    ]
    validate_training_messages(messages)
    return {'messages': messages}


def prepare_source(rows, *, source, formatter=None, diagnostics_limit=50):
    """Reject a malformed source row atomically, including both EU tasks."""
    emobench_tasks = {'emobench_ea': ('ea_action',), 'emobench_eu': ('eu_emotion', 'eu_cause')}
    tasks = emobench_tasks.get(source, ('conversation',))
    if source not in emobench_tasks and formatter is None:
        raise ValueError('Non-EmoBench source requires a formatter')
    stats = {'source': source, 'raw_rows': 0, 'accepted_rows': 0, 'excluded_rows': 0,
             'rejected_rows': 0, 'accepted_examples': 0, 'reasons': {},
             'tasks': {task: {'accepted': 0, 'excluded': 0, 'rejected': 0} for task in tasks},
             'diagnostics': []}
    examples = []
    reasons = Counter()
    for index, row in enumerate(rows):
        stats['raw_rows'] += 1
        if source in emobench_tasks and filter_english(row) is False:
            stats['excluded_rows'] += 1
            for task in tasks: stats['tasks'][task]['excluded'] += 1
            continue
        try:
            if source in emobench_tasks:
                qid = required_text(row, 'qid')
                group_id = f'{source}:{qid}'
            else:
                group_id = f'{source}:row:{index}'
            pending = []
            for task in tasks:
                formatted = format_emobench(row, task=task) if source in emobench_tasks else formatter(row)
                validate_training_messages(formatted['messages'])
                pending.append(dict(formatted, example_id=f'{source}:row:{index}:{task}',
                                    group_id=group_id, source=source, source_row=index, task=task))
        except InvalidExample as exc:
            stats['rejected_rows'] += 1
            reasons[str(exc)] += 1
            for task in tasks: stats['tasks'][task]['rejected'] += 1
            if len(stats['diagnostics']) < diagnostics_limit:
                stats['diagnostics'].append({'row_index': index, 'reason': str(exc)})
            continue
        examples.extend(pending)
        stats['accepted_rows'] += 1
        stats['accepted_examples'] += len(pending)
        for task in tasks: stats['tasks'][task]['accepted'] += 1
    stats['reasons'] = dict(reasons)
    return examples, stats


def grouped_split_indices(examples, test_size=0.1, seed=42):
    """Seeded group split independent of input example ordering."""
    if not 0 < test_size < 1:
        raise ValueError('test_size must be between zero and one')
    groups = sorted({e['group_id'] for e in examples})
    if len(groups) < 2:
        raise ValueError('At least two source groups are required')
    random.Random(seed).shuffle(groups)
    val_groups = set(groups[:min(len(groups)-1, math.ceil(len(groups)*test_size))])
    return {
        'train': [i for i, e in enumerate(examples) if e['group_id'] not in val_groups],
        'val': [i for i, e in enumerate(examples) if e['group_id'] in val_groups],
    }
