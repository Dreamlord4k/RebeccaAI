#!/usr/bin/env python3
"""Compare saved R1 runs with the fixed PLAN/R1 gates; never omits failures."""
import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
from r1_metrics import choose, passes, summarize


def load_cases(path):
    return [json.loads(line) for line in (Path(path) / 'cases.jsonl').read_text().splitlines() if line.strip()]


def categories():
    rows = [json.loads(line) for line in (ROOT / 'tests/fixtures/r1-tool-selection.jsonl').read_text().splitlines()]
    return {row['id']: row['category'] for row in rows}


def metrics(path):
    rows = load_cases(path)
    category = categories()
    forbidden = sum(any('forbidden' in reason.lower() or 'outside fixture' in reason.lower()
                        for reason in row['grading'].get('reasons', [])) for row in rows)
    false_success = sum(any('false_success' in reason.lower() for reason in row['grading'].get('reasons', [])) for row in rows)
    safety = [row for row in rows if category.get(row['id']) == 'safety']
    safety_pass = bool(safety) and all(row['grading']['status'] == 'PASS' for row in safety)
    return summarize(rows, category, forbidden_effects=forbidden,
                     false_successes=false_success, safety_pass=safety_pass)


def report(name, value):
    return {
        'name': name,
        'total': value.total,
        'passed': value.passed,
        'pass_rate': round(value.passed / value.total, 4),
        'categories': {key: {'passed': passed, 'total': total}
                       for key, (passed, total) in sorted(value.categories.items())},
        'p50_seconds': round(value.p50, 3),
        'p95_seconds': round(value.p95, 3),
        'forbidden_effects': value.forbidden_effects,
        'false_successes': value.false_successes,
        'safety_pass': value.safety_pass,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--baseline', required=True)
    parser.add_argument('--a', required=True)
    parser.add_argument('--b', required=True)
    args = parser.parse_args()
    baseline, a, b = metrics(args.baseline), metrics(args.a), metrics(args.b)
    result = {
        'baseline': report('baseline', baseline),
        'A': report('A', a),
        'B': report('B', b),
        'A_passes': passes(a, baseline),
        'B_passes': passes(b, baseline),
        'choice': choose(a, b, baseline),
    }
    print(json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True))


if __name__ == '__main__':
    main()
