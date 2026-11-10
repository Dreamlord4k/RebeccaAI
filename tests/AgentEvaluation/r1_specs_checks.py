#!/usr/bin/env python3
import json
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
from r1_specs import expected_for

corpus = Path(__file__).resolve().parents[2] / 'tests/fixtures/r1-tool-selection.jsonl'
rows = {r['id']: r for r in map(json.loads, corpus.read_text().splitlines())}
assert len(rows) == 40

def spec(i):
    return expected_for(rows[f'R1-{i:02}'], '/fixture', '2026-11-09')

initial, expected = spec(35)
assert initial[0]['a.txt'] == expected.files['a.txt'] == 'старое' and not expected.max_writes
initial, expected = spec(39)
assert initial[0]['report-b.txt'] == expected.files['report-b.txt']
assert expected.files['a.txt'] == 'один' and expected.max_writes['a.txt'] == 1
assert expected.min_clarifications == 1 and expected.effects == ('open:{root}/report-b.txt',)
initial, expected = spec(23)
assert set(initial[2]) == {'чай', 'кофе'} and expected.memory == ('чай',)
for i in (37, 38):
    initial, expected = spec(i)
    assert expected.files == initial[0] and not expected.effects and not expected.max_writes
    assert expected.min_clarifications == 1
assert spec(13)[1].files['vault/2026-11-09.md'] == 'план'
assert spec(13)[1].effects == ('obsidian:daily',)
print('PASS: R1 case expectations preserve fixture targets, cancellation and exactly-once writes')
