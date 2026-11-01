#!/usr/bin/env python3
"""Verify agent runner refuses unsafe temporary/report locations."""
import importlib.util
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / 'scripts'))
spec = importlib.util.spec_from_file_location('agent_runner', ROOT / 'scripts' / 'check-agent.py')
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)

assert runner.process_fixture_reply_valid('CPU: A — 30%, B — 20%, C — 10%')
assert not runner.process_fixture_reply_valid('CPU: A — 30%, B — 20%, C — 10%, 3 МБ памяти')
assert not runner.process_fixture_reply_valid('CPU: A — 30%, B — 20%')

with tempfile.TemporaryDirectory(prefix='agent-safety-', dir=ROOT / '.build') as directory:
    root = Path(directory)
    runner.ROOT = root
    runner.BUILD = root / '.build'
    target = root / 'target'
    target.mkdir()
    runner.BUILD.symlink_to(target, target_is_directory=True)
    sys.argv = ['check-agent.py', '--mode', 'deterministic']
    try:
        runner.main()
        raise AssertionError('symlinked build directory was accepted')
    except ValueError as error:
        if 'Unsafe build directory' not in str(error):
            raise
    runner.BUILD.unlink()
    runner.BUILD.mkdir()
    original = target / 'private.txt'
    original.write_text('unchanged')
    (runner.BUILD / 'report.json').symlink_to(original)
    sys.argv = ['check-agent.py', '--report', 'report.json']
    try:
        runner.main()
        raise AssertionError('symlinked report was accepted')
    except ValueError as error:
        if 'Report already exists' not in str(error):
            raise
    if original.read_text() != 'unchanged':
        raise AssertionError('target was modified')
print('PASS: agent runner rejects unsafe build and report paths')
