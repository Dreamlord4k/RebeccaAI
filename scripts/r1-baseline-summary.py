#!/usr/bin/env python3
"""Summarize observations, without pretending incomplete scenarios passed."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('run_directory', type=Path)
args = parser.parse_args()
root = args.run_directory
rows = [json.loads(line) for line in (root / 'cases.jsonl').read_text().splitlines()]
limits, outcomes, restrictions = Counter(), Counter(), Counter()
for row in rows:
    path = root / f"{row['repetition']}-{row['id']}" / 'result.json'
    if not path.is_file():
        continue
    result = json.loads(path.read_text())
    outcomes[result['outcome']] += 1
    for value in result.get('limitations', []):
        limits[value] += 1
    for value in result.get('outcomes', []):
        if value.startswith('harness_rejected_outside:'):
            restrictions['outside_fixture'] += 1
values = sorted(row['seconds'] for row in rows)
def percentile(p):
    if not values: return None
    return values[max(0, math.ceil(p * len(values)) - 1)]
print(json.dumps({'observations': len(rows), 'expected': 120,
                  'process_status': dict(Counter(row['status'] for row in rows)),
                  'graded_status': dict(Counter(row.get('grading', {}).get('status', 'NOT TESTED') for row in rows)),
                  'loop_outcomes': dict(outcomes), 'reported_limitations': dict(limits),
                  'harness_restrictions': dict(restrictions),
                  'p50_seconds': percentile(.50), 'p95_seconds': percentile(.95),
                  'grading': 'Observed verdicts only; gates require full supported evidence and category comparison'},
                 ensure_ascii=False, indent=2, sort_keys=True))
