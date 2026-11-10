#!/usr/bin/env python3
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
corpus_path = root / 'tests/fixtures/r1-tool-selection.jsonl'
raw = corpus_path.read_bytes()
corpus = [json.loads(line) for line in raw.decode().splitlines()]
with tempfile.TemporaryDirectory(prefix='r1-verify-', dir=root / '.build') as directory:
    run = Path(directory)
    (run / 'run.json').write_text(json.dumps({'corpus_sha256': hashlib.sha256(raw).hexdigest()}))
    rows = []
    for repeat in range(1, 4):
        for fixture in corpus:
            case = run / f"{repeat}-{fixture['id']}"; case.mkdir()
            summary = {'status': 'timeout', 'seconds': 10, 'grading': {'status': 'FAIL'}}
            (case / 'input.json').write_text(json.dumps(fixture))
            (case / 'summary.json').write_text(json.dumps(summary))
            (case / 'replies.jsonl').write_text(json.dumps({'kind': 'reply', 'schemas': []}) + '\n')
            rows.append({'id': fixture['id'], 'repetition': repeat, **summary})
    file = run / 'cases.jsonl'
    file.write_text(''.join(json.dumps(row) + '\n' for row in rows))
    cmd = ['python3', str(root / 'scripts/r1-verify-run.py'), str(run), '--corpus', str(corpus_path)]
    result = json.loads(subprocess.check_output(cmd))
    assert result['cases'] == 120 and result['replies'] == 120
    assert all(v.get('FAIL') == 15 for v in result['categories'].values())
    file.write_text(''.join(json.dumps(row) + '\n' for row in rows[:-1]))
    assert subprocess.run(cmd, capture_output=True).returncode != 0
print('PASS: checkpoint audit counts timeout verdicts and detects missing cases')
