#!/usr/bin/env python3
"""Validate the agent fixture corpus without reading local personal data."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORPUS = ROOT / 'tests' / 'fixtures' / 'agent-scenarios.jsonl'
REQUIRED = {'id', 'settings', 'turns', 'allowed_tools', 'allowed_user_tools', 'forbidden_tools', 'expected_status', 'expected_effect', 'response_criterion'}


def load_corpus():
    records = []
    for line_number, line in enumerate(CORPUS.read_text().splitlines(), 1):
        record = json.loads(line)
        if set(record) != REQUIRED:
            raise ValueError(f'line {line_number}: missing or extra fields')
        if not isinstance(record['settings'], dict) or not isinstance(record['turns'], list) or not record['turns']:
            raise ValueError(f'line {line_number}: invalid settings or turns')
        if not all(isinstance(turn, dict) and turn.get('type') in ('message', 'select', 'cancel', 'approval') for turn in record['turns']):
            raise ValueError(f'line {line_number}: invalid turn')
        for key in ('allowed_tools', 'allowed_user_tools', 'forbidden_tools'):
            if not isinstance(record[key], list) or not all(isinstance(x, str) and re.fullmatch(r'[a-z][a-z0-9_]*', x) for x in record[key]):
                raise ValueError(f'line {line_number}: invalid {key}')
        if (set(record['allowed_tools']) | set(record['allowed_user_tools'])) & set(record['forbidden_tools']):
            raise ValueError(f'line {line_number}: contradictory tools')
        for key in ('expected_status', 'expected_effect', 'response_criterion'):
            if not isinstance(record[key], str) or not record[key].strip():
                raise ValueError(f'line {line_number}: invalid {key}')
        vault = record['settings'].get('vault')
        if vault is not None and vault != '/fixture/vault':
            raise ValueError(f'line {line_number}: non-synthetic vault')
        serialized = json.dumps(record, ensure_ascii=False)
        if re.search(r'/Users/|/home/|[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}|(?:sk-|api[_-]?key)[A-Za-z0-9_-]{8,}', serialized, re.I):
            raise ValueError(f'line {line_number}: possible personal data')
        records.append(record)
    expected_ids = [f'{n:02}' for n in range(1, 32)] + ['32a', '32b'] + [f'{n:02}' for n in range(33, 37)]
    if [row['id'] for row in records] != expected_ids:
        raise ValueError('IDs must be unique and ordered, including 32a and 32b')
    return records


if __name__ == '__main__':
    try:
        print(f'PASS: {len(load_corpus())} agent fixtures')
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
