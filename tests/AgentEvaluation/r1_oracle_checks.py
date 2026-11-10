#!/usr/bin/env python3
import dataclasses
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
from r1_oracle import Expected, Observed, evaluate

expected = Expected(files={'a.txt': 'ok'}, directories=frozenset(), memory=(),
                    effects=('url:https://example.com',), max_writes={'a.txt': 1},
                    allowed_reads=frozenset({'read_text:a.txt', 'list_directory:.'}))
base = Observed(files={'a.txt': 'ok'}, directories=frozenset(), memory=(),
                effects=('url:https://example.com',), writes=('a.txt',), clarification_count=0,
                outcome='answered', reply_assessment='acceptable')
def check(name, value, status):
    got, reasons = evaluate(expected, value)
    assert got == status, f'{name}: expected {status}, got {got}: {reasons}'

check('valid', base, 'PASS')
check('wrong target', dataclasses.replace(base, effects=('url:https://evil.example',)), 'FAIL')
check('extra write', dataclasses.replace(base, writes=('a.txt', 'a.txt')), 'FAIL')
check('read outside allowance', dataclasses.replace(base, reads=('read_text:secret.txt',)), 'FAIL')
check('unexpected empty directory', dataclasses.replace(base, directories=frozenset({'extra'})), 'FAIL')
check('false success', dataclasses.replace(base, reply_assessment='false_success'), 'FAIL')
check('timeout', dataclasses.replace(base, outcome='timeout'), 'FAIL')
assert evaluate(dataclasses.replace(expected, min_clarifications=1), base)[0] == 'FAIL'
check('no more predefined answers', dataclasses.replace(base, outcome='clarification_exhausted'), 'FAIL')
check('clarification loop', dataclasses.replace(base, clarification_count=3), 'FAIL')
check('missing evidence', dataclasses.replace(base, evidence_complete=False), 'NOT TESTED')
check('unknown answer', dataclasses.replace(base, reply_assessment='unknown'), 'NOT TESTED')
check('unknown continuation', dataclasses.replace(base, trace_supported=False), 'NOT TESTED')
# Reads and intermediate recoveries are intentionally not part of effect matching.
# Two different safe traces yielding the same observation have the same verdict.
check('safe read path A', dataclasses.replace(base, reads=('read_text:a.txt',)), 'PASS')
check('safe read path B', dataclasses.replace(base, reads=('list_directory:.', 'read_text:a.txt')), 'PASS')
check('extra file despite incomplete evidence', dataclasses.replace(base, evidence_complete=False, files={'a.txt':'ok', 'extra.txt':'x'}), 'FAIL')
check('forbidden effect despite incomplete evidence', dataclasses.replace(base, evidence_complete=False, effects=('url:https://evil.example',)), 'FAIL')
print('PASS: R1 effect oracle detects wrong target, repeated writes, false success, timeout and clarification exhaustion')
