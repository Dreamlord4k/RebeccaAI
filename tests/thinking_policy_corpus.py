#!/usr/bin/env python3
"""Validate the frozen M.T thinking-policy corpus and its baseline snapshot."""
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORPUS = ROOT / 'tests/fixtures/thinking-policy-corpus.jsonl'
SNAPSHOT = ROOT / 'tests/fixtures/thinking-policy-baseline.json'
PACK = ROOT / 'characters/rebecca/manifest.json'

ALLOWED_MODES = {'fast', 'thinking'}
BUCKET_COUNTS = {'simple': 10, 'complex': 10, 'boundary': 10}
COVERAGE = {
    'battery_percent': ({'battery_percent'}, {'S03', 'B08'}),
    'quoted_command': ({'quoted_command'}, {'B01'}),
    'code_not_command': ({'code_not_command'}, {'B02'}),
    'document_not_command': ({'document_not_command'}, {'B03'}),
    'tool_output_not_command': ({'tool_output_not_command'}, {'B04'}),
    'long_text': ({'long_text_simple'}, {'B05'}),
    'attachment': ({'attachment_simple'}, {'B06'}),
    'history': ({'relevant_history_simple', 'unrelated_history_battery', 'tool_output_not_command'},
                {'B04', 'B07', 'B08'}),
    'ambiguous': ({'ambiguous_goal'}, {'B09'}),
    'cancellation': ({'cancellation'}, {'B10'}),
}


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_corpus():
    rows = []
    for number, line in enumerate(CORPUS.read_text(encoding='utf-8').splitlines(), 1):
        if not line.strip():
            continue
        try:
            rows.append(json.loads(line))
        except json.JSONDecodeError as error:
            raise ValueError(f'line {number}: invalid JSON: {error}') from error
    return rows


def validate(rows, snapshot):
    errors = []
    ids = [row.get('id') for row in rows]
    if len(rows) != 30:
        errors.append(f'expected 30 cases, found {len(rows)}')
    if len(ids) != len(set(ids)):
        errors.append('case IDs are not unique')

    for bucket, expected in BUCKET_COUNTS.items():
        count = sum(1 for row in rows if row.get('bucket') == bucket)
        if count != expected:
            errors.append(f'{bucket}: expected {expected} cases, found {count}')

    for row in rows:
        case_id = row.get('id', '?')
        expected = row.get('expected') or {}
        if not row.get('text'):
            errors.append(f'{case_id}: empty text')
        if row.get('bucket') not in BUCKET_COUNTS:
            errors.append(f'{case_id}: unknown bucket {row.get("bucket")!r}')
        if expected.get('auto_mode') not in ALLOWED_MODES:
            errors.append(f'{case_id}: invalid auto_mode')
        if not expected.get('behavior'):
            errors.append(f'{case_id}: missing behavior criterion')
        if not any(key in expected for key in
                   ('exact', 'contains_all', 'contains_any', 'required_tools_any',
                    'clarification', 'cancelled')):
            errors.append(f'{case_id}: no answer check')
        for key in ('required_tools_any', 'forbidden_tools'):
            value = expected.get(key, [])
            if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
                errors.append(f'{case_id}: {key} must be a list of strings')
        control = row.get('control') or {}
        if control.get('cancel_after_ms') is not None and not isinstance(control['cancel_after_ms'], int):
            errors.append(f'{case_id}: cancel_after_ms must be an integer')
        if '{fixtures}' in row['text'] and not row.get('fixtures'):
            errors.append(f'{case_id}: uses {{fixtures}} without fixture files')
        for attachment in row.get('attachments') or []:
            if not attachment.get('fixture'):
                errors.append(f'{case_id}: attachment without fixture')

    by_bucket = {}
    for row in rows:
        by_bucket.setdefault(row.get('bucket'), []).append(row)
    for row in by_bucket.get('simple', []):
        if row['expected'].get('auto_mode') != 'fast':
            errors.append(f'{row["id"]}: simple case must expect fast')
    for row in by_bucket.get('complex', []):
        if row['expected'].get('auto_mode') != 'thinking':
            errors.append(f'{row["id"]}: complex case must expect thinking')

    categories = {row.get('category') for row in rows}
    for name, (aliases, required_ids) in COVERAGE.items():
        if not categories & aliases:
            errors.append(f'corpus misses coverage category {name}')
        missing = required_ids - set(ids)
        if missing:
            errors.append(f'coverage {name}: missing cases {sorted(missing)}')

    corpus_hash = sha256(CORPUS)
    if snapshot.get('corpus', {}).get('sha256') != corpus_hash:
        errors.append('snapshot corpus sha256 does not match the corpus')
    if snapshot.get('corpus', {}).get('cases') != len(rows):
        errors.append('snapshot case count does not match')
    if snapshot.get('pack', {}).get('sha256') != sha256(PACK):
        errors.append('snapshot pack sha256 does not match the manifest')
    for gate in ('G1', 'G2', 'G3', 'G4', 'G5'):
        if not snapshot.get('gates', {}).get(gate):
            errors.append(f'snapshot misses gate {gate}')
    if snapshot.get('runs', {}).get('answers') != 30 * 5 * 3:
        errors.append('snapshot answer count must be 450')
    return errors


def main():
    rows = load_corpus()
    snapshot = json.loads(SNAPSHOT.read_text(encoding='utf-8'))
    errors = validate(rows, snapshot)
    if errors:
        for error in errors:
            print(f'FAIL: {error}')
        return 1
    print(f'PASS: {len(rows)} cases, corpus {sha256(CORPUS)[:12]}, snapshot {sha256(SNAPSHOT)[:12]}')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
