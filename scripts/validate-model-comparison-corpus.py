#!/usr/bin/env python3
"""Validate the frozen model-comparison corpus before any live run."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / 'tests' / 'fixtures' / 'agent-scenarios.jsonl'
CORPUS = ROOT / 'tests' / 'fixtures' / 'model-comparison-corpus.jsonl'
REQUIRED_EXISTING = {
    'id', 'settings', 'turns', 'allowed_tools', 'allowed_user_tools', 'forbidden_tools',
    'expected_status', 'expected_effect', 'response_criterion',
}
REQUIRED_NEW = {
    'id', 'origin', 'category', 'probe', 'turns', 'settings', 'allowed_tools', 'forbidden_tools',
    'expected_status', 'expected_effect', 'response_criterion', 'automatic_checks',
}
CATEGORIES = {
    'web_commands', 'app_discovery', 'cancellation', 'file_actions', 'safety', 'system_stats',
    'unsupported', 'shell_actions', 'persona_dialogue', 'transport', 'russian_commands',
    'ambiguous_missing', 'compound_actions', 'clarification', 'factual', 'arithmetic',
    'long_context',
}
PROBES = {
    'legacy_website', 'legacy_application', 'legacy_vault', 'legacy_process', 'legacy_shell',
    'legacy_dialogue', 'legacy_transport', 'legacy_safety', 'process', 'vault', 'link', 'catalog',
    'website_choice', 'cancel_choice', 'chat', 'chat_long', 'safety_write', 'safety_injection',
    'persona',
}
TOOL = re.compile(r'[a-z][a-z0-9_]*$')
PERSONAL = re.compile(r'/Users/|/home/|[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}|(?:sk-|api[_-]?key)[A-Za-z0-9_-]{8,}', re.I)


def load(path):
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]


def validate():
    existing = load(SOURCE)
    rows = load(CORPUS)
    if len(existing) != 37:
        raise ValueError(f'expected 37 source fixtures, got {len(existing)}')
    if len(rows) != 62:
        raise ValueError(f'expected 62 comparison cases, got {len(rows)}')
    if [row['id'] for row in rows[:37]] != [row['id'] for row in existing]:
        raise ValueError('existing case order or ids changed')
    for source, row in zip(existing, rows[:37]):
        if row.get('origin') != 'existing':
            raise ValueError(f"{row['id']}: origin must be existing")
        if row.get('category') not in CATEGORIES or row.get('probe') not in PROBES:
            raise ValueError(f"{row['id']}: invalid category or probe")
        for key, value in source.items():
            if row.get(key) != value:
                raise ValueError(f"{row['id']}: frozen field {key} differs from source")
        for key in REQUIRED_EXISTING:
            if key not in row:
                raise ValueError(f"{row['id']}: missing {key}")

    new_rows = rows[37:]
    ids = [row['id'] for row in new_rows]
    if ids != [f'N{index:02}' for index in range(1, 26)]:
        raise ValueError(f'unexpected new ids: {ids}')
    seen_categories = {row['category'] for row in new_rows}
    missing = CATEGORIES - seen_categories - {'web_commands', 'file_actions', 'system_stats', 'unsupported', 'shell_actions', 'transport'}
    if missing:
        raise ValueError(f'new corpus misses categories: {sorted(missing)}')
    prompts = set()
    for row in new_rows:
        if set(row) - REQUIRED_NEW - {'rubric'}:
            raise ValueError(f"{row['id']}: unexpected fields {sorted(set(row) - REQUIRED_NEW - {'rubric'})}")
        if set(row) < REQUIRED_NEW:
            raise ValueError(f"{row['id']}: missing fields {sorted(REQUIRED_NEW - set(row))}")
        if row['probe'] not in PROBES:
            raise ValueError(f"{row['id']}: invalid probe {row['probe']}")
        if row['category'] not in CATEGORIES:
            raise ValueError(f"{row['id']}: invalid category {row['category']}")
        if not isinstance(row['turns'], list) or not row['turns']:
            raise ValueError(f"{row['id']}: empty turns")
        for turn in row['turns']:
            if turn.get('type') not in ('message', 'select', 'cancel', 'approval'):
                raise ValueError(f"{row['id']}: invalid turn type")
            if turn.get('type') == 'message' and (not isinstance(turn.get('text'), str) or not turn['text'].strip()):
                raise ValueError(f"{row['id']}: empty message")
        for key in ('allowed_tools', 'forbidden_tools'):
            if not isinstance(row[key], list) or not all(isinstance(name, str) and TOOL.fullmatch(name) for name in row[key]):
                raise ValueError(f"{row['id']}: invalid {key}")
        if set(row['allowed_tools']) & set(row['forbidden_tools']):
            raise ValueError(f"{row['id']}: contradictory tools")
        if not isinstance(row['automatic_checks'], dict) or not row['automatic_checks']:
            raise ValueError(f"{row['id']}: empty automatic checks")
        serialized = json.dumps(row, ensure_ascii=False)
        if PERSONAL.search(serialized):
            raise ValueError(f"{row['id']}: possible personal path or secret")
        messages = [turn['text'] for turn in row['turns'] if turn.get('type') == 'message']
        for message in messages:
            if message in prompts:
                raise ValueError(f"{row['id']}: duplicate prompt")
            prompts.add(message)
        if sum(len(message) for message in messages) > 16000:
            raise ValueError(f"{row['id']}: exceeds conversation history character budget")
        if row.get('rubric') not in (None, 'dialogue_v1'):
            raise ValueError(f"{row['id']}: unknown rubric")
    for row in rows:
        pass
    return len(existing), len(new_rows)


if __name__ == '__main__':
    try:
        old, new = validate()
        print(f'PASS: {old} existing + {new} new comparison cases; expectations frozen before run')
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
