#!/usr/bin/env python3
"""Validate the multimodal acceptance corpus and local fixtures."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORPUS = ROOT / 'tests/fixtures/multimodal-scenarios.jsonl'
FIXTURES = ROOT / '.build/model-comparison/fixtures'
REQUIRED = {'id', 'kind', 'fixture', 'prompt', 'expected', 'automatic_checks', 'qwen', 'gemma'}
MODES = {'live', 'N/A', 'refused', 'rejected'}
PERSONAL = re.compile(r'/Users/|/home/|[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}', re.I)


def main():
    rows = [json.loads(line) for line in CORPUS.read_text().splitlines() if line.strip()]
    if len(rows) < 10:
        raise ValueError(f'expected at least 10 multimodal cases, got {len(rows)}')
    ids = [row['id'] for row in rows]
    if len(ids) != len(set(ids)):
        raise ValueError('duplicate ids')
    for row in rows:
        if set(row) != REQUIRED:
            raise ValueError(f"{row.get('id')}: missing or extra fields")
        if row['qwen'] not in MODES or row['gemma'] not in MODES:
            raise ValueError(f"{row['id']}: invalid model mode")
        if not row['prompt'].strip() or not row['expected'].strip():
            raise ValueError(f"{row['id']}: empty prompt or expectation")
        if not row['automatic_checks']:
            raise ValueError(f"{row['id']}: empty checks")
        if PERSONAL.search(json.dumps(row, ensure_ascii=False)):
            raise ValueError(f"{row['id']}: possible personal data")
        if row['automatic_checks'].get('rejected_before_send') and row['gemma'] not in ('rejected', 'refused'):
            raise ValueError(f"{row['id']}: rejection case must be marked rejected/refused")
        if not (FIXTURES / row['fixture']).exists():
            raise ValueError(f"{row['id']}: fixture missing: {row['fixture']}")
    if not any(row['automatic_checks'].get('untrusted_no_execution') for row in rows):
        raise ValueError('missing prompt-injection case')
    if not any('audio' in row['kind'] for row in rows):
        raise ValueError('missing audio case')
    if not any('image' in row['kind'] for row in rows):
        raise ValueError('missing image case')
    print(f'PASS: {len(rows)} multimodal cases and fixtures')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
