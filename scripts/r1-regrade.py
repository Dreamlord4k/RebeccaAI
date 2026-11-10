#!/usr/bin/env python3
"""Re-evaluate preserved observations without modifying their checkpoints."""
import argparse
import json
from pathlib import Path
from r1_grade import score

parser = argparse.ArgumentParser()
parser.add_argument('directory', type=Path)
parser.add_argument('--output', type=Path, required=True)
args = parser.parse_args()
if args.output.exists():
    raise SystemExit('output already exists')
rows = []
for line in (args.directory / 'cases.jsonl').read_text().splitlines():
    row = json.loads(line)
    case = args.directory / f"{row['repetition']}-{row['id']}"
    result = case / 'result.json'
    if result.exists():
        row['grading'] = score(json.loads((case / 'input.json').read_text()),
                               json.loads(result.read_text()), str(case.resolve() / 'root'), row['fixture_date'])
    rows.append(row)
with args.output.open('x') as stream:
    for row in rows:
        stream.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + '\n')
print(f'Regraded {len(rows)} preserved observations; original checkpoints unchanged')
