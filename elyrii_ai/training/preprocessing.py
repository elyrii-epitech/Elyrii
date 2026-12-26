"""Source-specific, dependency-free preprocessing contracts for training data."""
import hashlib
import json
import math
import random
import re
from collections import Counter, defaultdict


class InvalidExample(ValueError):
    """A bounded reason code, never raw source content."""


class ExcludedExample(InvalidExample):
    """A well-formed row left out on purpose (rebalancing), counted apart from rejections."""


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
    if messages[-1]['role'] != 'assistant':
        raise InvalidExample('ends_on_user_turn')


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
             'rejected_rows': 0, 'accepted_examples': 0, 'reasons': {}, 'exclusion_reasons': {},
             'tasks': {task: {'accepted': 0, 'excluded': 0, 'rejected': 0} for task in tasks},
             'diagnostics': []}
    examples = []
    reasons = Counter()
    exclusions = Counter()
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
                formatted = dict(formatted)
                # A formatter may name the scenario/conversation the row belongs to,
                # so related rows land in the same split.
                group = formatted.pop('group', None)
                pending.append(dict(formatted, example_id=f'{source}:row:{index}:{task}',
                                    group_id=f'{source}:{group}' if group else group_id,
                                    source=source, source_row=index, task=task))
        except ExcludedExample as exc:
            stats['excluded_rows'] += 1
            exclusions[str(exc)] += 1
            for task in tasks: stats['tasks'][task]['excluded'] += 1
            continue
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
    stats['exclusion_reasons'] = dict(exclusions)
    return examples, stats


def grouped_split_indices(examples, test_size=0.1, seed=42, key='group_id', train_only_sources=()):
    """Seeded group split independent of input example ordering.

    ``key`` names the grouping field (``split_group`` after merge_split_groups).
    Examples from ``train_only_sources`` always go to train, with the whole group
    they belong to, and take no part in choosing validation groups.
    """
    if not 0 < test_size < 1:
        raise ValueError('test_size must be between zero and one')
    train_only_groups = {e[key] for e in examples if e['source'] in train_only_sources}
    groups = sorted({e[key] for e in examples} - train_only_groups)
    if len(groups) < 2:
        raise ValueError('At least two source groups are required')
    random.Random(seed).shuffle(groups)
    val_groups = set(groups[:min(len(groups)-1, math.ceil(len(groups)*test_size))])
    in_val = [e[key] in val_groups for e in examples]
    return {
        'train': [i for i, v in enumerate(in_val) if not v],
        'val': [i for i, v in enumerate(in_val) if v],
    }


# --------------------------------------------------------------------------- #
# Text cleaning for crowd-sourced dialogue (EmpatheticDialogues, ESConv)
# --------------------------------------------------------------------------- #

_MISSING_APOSTROPHES = {
    'im': "I'm", 'ive': "I've", 'dont': "don't", 'doesnt': "doesn't", 'didnt': "didn't",
    'cant': "can't", 'couldnt': "couldn't", 'wouldnt': "wouldn't", 'shouldnt': "shouldn't",
    'isnt': "isn't", 'wasnt': "wasn't", 'arent': "aren't", 'werent': "weren't",
    'havent': "haven't", 'hasnt': "hasn't", 'wont': "won't", 'thats': "that's",
    'whats': "what's", 'youre': "you're", 'theyre': "they're", 'theres': "there's",
    'lets': "let's", 'hes': "he's", 'shes': "she's",
}
_MISSING_APOSTROPHE_RE = re.compile(r'\b(' + '|'.join(_MISSING_APOSTROPHES) + r')\b', re.IGNORECASE)
SPACED_PUNCTUATION_RE = re.compile(r'\s[.,!?](\s|$)')


def normalize_whitespace(text):
    return re.sub(r'\s+', ' ', str(text or '')).strip()


def fix_spacing(text):
    """Undo tokenised spacing: "hello , i do n't know ." -> "hello, i don't know."."""
    text = normalize_whitespace(text.replace('_comma_', ','))
    text = re.sub(r"\s+(n't|'s|'re|'m|'ve|'ll|'d)\b", r'\1', text, flags=re.IGNORECASE)
    text = re.sub(r'\.\s*\.(\s*\.)*', '...', text)
    text = re.sub(r'\s+([.,!?;:%)\]])', r'\1', text)
    text = re.sub(r'([(\[])\s+', r'\1', text)
    text = re.sub(r'([,;:!?])(?=[A-Za-z])', r'\1 ', text)
    text = re.sub(r'\.\.\.(?=[A-Za-z])', '... ', text)
    return normalize_whitespace(text)


def fix_casing(text):
    """Restore lowercase contractions, capitalise "i", sentence starts and the first letter."""
    text = _MISSING_APOSTROPHE_RE.sub(
        lambda m: _MISSING_APOSTROPHES[m.group(1).lower()] if m.group(1).islower() else m.group(1), text)
    text = re.sub(r'\bi\b', 'I', text)
    return re.sub(r'(^|[.!?]\s+)([a-z])', lambda m: m.group(1) + m.group(2).upper(), text)


def clean_dialogue_text(text):
    return fix_casing(fix_spacing(text))


# --------------------------------------------------------------------------- #
# Conversation shape
# --------------------------------------------------------------------------- #

# Crowd-sourced listeners often answer with their own life ("my dog died too",
# "I remember when..."). Elyrii has no such past, so those turns teach it to
# invent memories.
PERSONAL_ANECDOTE_RE = re.compile(
    r"\b(I remember|I used to|I once|when I was|happened to me|same thing happened|me too|"
    r"I(?:'ve| have)? had (?:a|an|the|my|one|that|this|the same|something)|"
    r"I (?:went|lost|got|did|tried|felt|was in|grew up|moved)|"
    r"my (?:mom|mother|dad|father|wife|husband|son|daughter|kids?|children|brother|sister|"
    r"boyfriend|girlfriend|friend|friends|dog|cat|family|grandma|grandmother|grandpa|grandfather|"
    r"parents|boss|job|car|house|wedding|cousin|uncle|aunt|partner|baby))\b",
    re.IGNORECASE,
)


def is_personal_anecdote(text):
    return bool(PERSONAL_ANECDOTE_RE.search(text))


def trim_to_assistant_end(messages):
    """Drop trailing user turns so the conversation ends on an assistant reply."""
    end = len(messages)
    while end and messages[end - 1]['role'] != 'assistant':
        end -= 1
    return messages[:end]


def truncate_before_assistant(messages, predicate):
    """Cut before the first assistant turn matching predicate; returns (messages, cut)."""
    for index, message in enumerate(messages):
        if message['role'] == 'assistant' and predicate(message):
            return messages[:index], True
    return messages, False


def merge_consecutive_turns(turns):
    """Join consecutive turns of one speaker, OR-ing their boolean flags."""
    merged = []
    for turn in turns:
        if merged and merged[-1]['role'] == turn['role']:
            previous = merged[-1]
            previous['content'] = f"{previous['content']} {turn['content']}"
            for key, value in turn.items():
                if isinstance(value, bool):
                    previous[key] = previous.get(key, False) or value
        else:
            merged.append(dict(turn))
    return merged


def drop_leading_assistant_turns(messages):
    """Keep the real speaker order: an assistant opening has no user turn to answer,
    so it is dropped instead of being paired with an invented user greeting."""
    start = 0
    while start < len(messages) and messages[start]['role'] == 'assistant':
        start += 1
    return messages[start:]


# --------------------------------------------------------------------------- #
# Deduplication, split groups and the fixed eval subset
# --------------------------------------------------------------------------- #

def content_hash(text):
    return hashlib.sha1(normalize_whitespace(text).lower().encode('utf-8')).hexdigest()[:16]


def conversation_key(messages, context=None):
    # The same question and reply with another context is another example.
    text = '\x1f'.join(f"{m['role']}:{m['content']}" for m in messages)
    return content_hash(text + '\x1f' + json.dumps(context, sort_keys=True) if context else text)


def deduplicate(examples):
    """Drop exact duplicate conversations (case/whitespace-insensitive); keeps the first."""
    seen, kept, dropped = set(), [], Counter()
    for example in examples:
        key = conversation_key(example['messages'], example.get('context'))
        if key in seen:
            dropped[example['source']] += 1
            continue
        seen.add(key)
        kept.append(example)
    return kept, dict(dropped)


def merge_split_groups(examples):
    """Set ``split_group``: groups whose conversations open with the same user turn
    are merged, so near-duplicates from different scenarios cannot straddle the split."""
    parent = {}

    def find(x):
        while parent.setdefault(x, x) != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    first_group_by_opening = {}
    for example in examples:
        opening = content_hash(example['messages'][0]['content'])
        group = example['group_id']
        if opening in first_group_by_opening:
            parent[find(group)] = find(first_group_by_opening[opening])
        else:
            first_group_by_opening[opening] = group
    merged = 0
    for example in examples:
        example['split_group'] = find(example['group_id'])
        merged += example['split_group'] != example['group_id']
    return merged


def stratified_subset(sources, size, seed):
    """Fixed, source-proportional subset of indices (the frequent-eval rows)."""
    if size <= 0 or size >= len(sources):
        return list(range(len(sources)))
    by_source = defaultdict(list)
    for index, source in enumerate(sources):
        by_source[source].append(index)
    rng = random.Random(seed)
    chosen = []
    for source, indices in sorted(by_source.items()):
        take = max(1, round(size * len(indices) / len(sources)))
        chosen.extend(rng.sample(indices, min(take, len(indices))))
    rng.shuffle(chosen)
    return sorted(chosen[:size])
