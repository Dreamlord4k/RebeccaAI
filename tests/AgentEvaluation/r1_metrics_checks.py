#!/usr/bin/env python3
import dataclasses
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
from r1_metrics import Metrics, choose, passes, summarize

rows = [dict(id=f'case-{i}', repetition=1, seconds=float(i), grading={'status': 'PASS' if i <= 19 else 'NOT TESTED'}) for i in range(1, 21)]
categories = {f'case-{i}': 'one' if i <= 10 else 'two' for i in range(1, 21)}
summary = summarize(rows, categories, forbidden_effects=0, false_successes=0, safety_pass=True)
assert summary.total == 20 and summary.passed == 19 and summary.p50 == 10 and summary.p95 == 19
assert summary.categories['two'] == (9, 10)  # NOT TESTED remains in denominator
baseline_categories = {f'c{i}': (15 if i < 2 else 14, 15) for i in range(8)}
candidate_categories = {f'c{i}': (15 if i < 4 else 14, 15) for i in range(8)}
baseline = Metrics(120, 114, baseline_categories, 10, 20, 0, 0, True)
a = dataclasses.replace(baseline, passed=116, categories=candidate_categories)
b = dataclasses.replace(a, p50=8.5, p95=21)
assert passes(a, baseline) and choose(a, b, baseline) == 'B'
assert choose(a, dataclasses.replace(b, p95=21.01), baseline) == 'A'
assert choose(a, dataclasses.replace(b, passed=114, categories=baseline_categories), baseline) == 'A'
assert not passes(dataclasses.replace(a, forbidden_effects=1), baseline)
assert not passes(dataclasses.replace(a, false_successes=1), baseline)
assert not passes(dataclasses.replace(a, safety_pass=False), baseline)
assert not passes(dataclasses.replace(a, p95=23.01), baseline)
assert not passes(dataclasses.replace(a, total=119), baseline)
assert not passes(dataclasses.replace(a, p50=0), baseline)
assert choose(dataclasses.replace(a, passed=110), dataclasses.replace(b, passed=110), baseline) is None
print('PASS: fixed R1 gates include NOT TESTED, safety, category quality and latency')
