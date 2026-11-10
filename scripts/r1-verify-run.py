#!/usr/bin/env python3
"""Audit saved R1 checkpoints without replaying model responses."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import math
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('directory', type=Path)
parser.add_argument('--corpus', type=Path, required=True)
parser.add_argument('--reference', type=Path)
args = parser.parse_args()
run = json.loads((args.directory / 'run.json').read_text())
corpus_bytes = args.corpus.read_bytes()
if hashlib.sha256(corpus_bytes).hexdigest() != run['corpus_sha256']:
    raise SystemExit('corpus checksum mismatch')
corpus = {x['id']: x for x in map(json.loads, corpus_bytes.decode().splitlines())}
if args.reference:
    reference = json.loads(args.reference.read_text())
    for key in ('profile', 'digest', 'character_manifest_sha256', 'corpus_sha256'):
        if run[key] != reference[key]:
            raise SystemExit(f'profile mismatch: {key}')
rows = [json.loads(x) for x in (args.directory / 'cases.jsonl').read_text().splitlines()]
required = {(i, key) for i in range(1, 4) for key in corpus}
actual = {(r['repetition'], r['id']) for r in rows}
if len(rows) != len(required) or actual != required:
    raise SystemExit('checkpoint set incomplete or duplicated')
by_category = defaultdict(Counter)
reply_count = 0
for row in rows:
    case = args.directory / f"{row['repetition']}-{row['id']}"
    if json.loads((case / 'input.json').read_text()) != corpus[row['id']]:
        raise SystemExit(f"fixture mismatch: {row['id']}")
    summary = json.loads((case / 'summary.json').read_text())
    if summary != {k: v for k, v in row.items() if k not in ('id', 'repetition')}:
        raise SystemExit(f"summary mismatch: {row['id']}")
    grade = row.get('grading', {}).get('status', 'NOT TESTED')
    if grade not in ('PASS', 'FAIL', 'NOT TESTED'):
        raise SystemExit(f"invalid grade: {row['id']}")
    by_category[corpus[row['id']]['category']][grade] += 1
    checkpoint = case / 'replies.jsonl'
    if checkpoint.exists():
        for line in checkpoint.read_text().splitlines():
            event = json.loads(line)
            if 'thinking' in event or 'reasoning' in event:
                raise SystemExit(f"hidden reasoning field: {row['id']}")
            if event.get('kind') == 'reply': reply_count += 1
values = sorted(float(row['seconds']) for row in rows)
def percentile(p): return values[max(0, math.ceil(len(values) * p) - 1)]
result = {'cases': len(rows), 'replies': reply_count, 'categories': {k: dict(v) for k,v in sorted(by_category.items())},
          'p50_seconds': percentile(.5), 'p95_seconds': percentile(.95),
          'verdict': 'CHECKPOINTS VERIFIED; unsupported cases are not passes'}
print(json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True))
