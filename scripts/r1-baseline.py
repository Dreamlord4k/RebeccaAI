#!/usr/bin/env python3
"""Initial R1 observation harness; incomplete cases must remain NOT TESTED."""
import argparse
import datetime
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import urllib.request

from r1_grade import score

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / '.build'
CORPUS = ROOT / 'tests/fixtures/r1-tool-selection.jsonl'


def save_json(path, value):
    temporary = path.with_suffix(path.suffix + '.tmp')
    temporary.write_text(json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2) + '\n')
    os.replace(temporary, path)


def source_hash(paths):
    digest = hashlib.sha256()
    for path in sorted(paths):
        relative = path.relative_to(ROOT).as_posix().encode()
        digest.update(len(relative).to_bytes(4, 'big')); digest.update(relative)
        data = path.read_bytes()
        digest.update(len(data).to_bytes(8, 'big')); digest.update(data)
    return digest.hexdigest()


def profile():
    spec = importlib.util.spec_from_file_location('agent_evaluation', ROOT / 'scripts/check-agent.py')
    module = importlib.util.module_from_spec(spec)
    sys.path.insert(0, str(ROOT / 'scripts'))
    spec.loader.exec_module(module)
    return module.resolve_evaluation_profile(), module.profile_environment


def warm(model, settings, output):
    for mode, predict, temp in [('chat', settings['num_predict_chat'], settings['chat_temperature']),
                                 ('action', settings['num_predict_action'], settings['action_temperature'])]:
        payload = {'model': model, 'messages': [{'role': 'user', 'content': 'Ответь одним словом: да'}],
                   'stream': False, 'think': False, 'keep_alive': f"{settings['idle_seconds']}s",
                   'options': {'num_ctx': settings['context_tokens'], 'num_predict': predict,
                               'temperature': temp, 'top_p': settings['top_p'], 'top_k': settings['top_k']}}
        request = urllib.request.Request('http://127.0.0.1:11434/api/chat', data=json.dumps(payload).encode(),
                                         headers={'Content-Type': 'application/json'})
        started = time.monotonic()
        try:
            with urllib.request.urlopen(request, timeout=settings['request_timeout_seconds']) as response:
                result = json.load(response)
            save_json(output / f'warmup-{mode}.json', {'status': 'ok', 'seconds': time.monotonic()-started,
                      'profile': payload['options'], 'think': False, 'load_duration': result.get('load_duration')})
        except (OSError, TimeoutError) as error:
            save_json(output / f'warmup-{mode}.json', {'status': 'error', 'error': str(error),
                                                       'seconds': time.monotonic()-started})
            raise


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', required=True, help='new directory name under .build')
    parser.add_argument('--selection-mode', choices=['all', 'groups', 'legacy'], default='groups')
    parser.add_argument('--repetitions', type=int, choices=[1, 2, 3], default=3)
    parser.add_argument('--validate-only', action='store_true')
    args = parser.parse_args()
    if Path(args.output).name != args.output or args.output in ('', '.', '..'):
        parser.error('output must be a simple new directory name')
    rows = [json.loads(line) for line in CORPUS.read_text().splitlines()]
    if len(rows) != 40 or len({row['id'] for row in rows}) != 40:
        raise ValueError('corpus must contain 40 unique cases')
    counts = {key: sum(row['category'] == key for row in rows) for key in {row['category'] for row in rows}}
    if len(counts) != 8 or set(counts.values()) != {5}:
        raise ValueError('corpus must contain eight categories of five')
    if args.validate_only:
        print('PASS: 40 unique cases, eight categories of five')
        return
    settings, profile_environment = profile()
    binary = BUILD / 'r1-baseline-probe'
    if not binary.is_file():
        raise FileNotFoundError('compile r1-baseline-probe first')
    output = BUILD / args.output
    output.mkdir(exist_ok=False)
    tags = json.load(urllib.request.urlopen('http://127.0.0.1:11434/api/tags', timeout=10))
    matching = [item for item in tags['models'] if item['name'] == settings['name']]
    if len(matching) != 1:
        raise ValueError('default model tag not present exactly once')
    save_json(output / 'run.json', {'profile': settings, 'digest': matching[0]['digest'],
              'selection_mode': args.selection_mode, 'repetitions': args.repetitions,
              'corpus_sha256': hashlib.sha256(CORPUS.read_bytes()).hexdigest(),
              'character_manifest_sha256': hashlib.sha256((ROOT / 'characters/rebecca/manifest.json').read_bytes()).hexdigest(),
              'core_source_sha256': source_hash((ROOT / 'Sources/RebeccAICore').rglob('*.swift')),
              'probe_sha256': hashlib.sha256(binary.read_bytes()).hexdigest(),
              'production_commit': os.environ.get('R1_PRODUCTION_COMMIT') or subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
              'limitations': 'ungraded initial observation; see each result and docs/tool-selection.md'})
    environment = dict(os.environ, **profile_environment(settings), R1_SELECTION_MODE=args.selection_mode)
    # An isolated source checkout must share the original workspace's lock;
    # otherwise two local evaluations could contend for one model unnoticed.
    lock_path = Path(os.environ.get('R1_MODEL_LOCK_PATH', str(BUILD / 's8c-dialogues.lock')))
    if not lock_path.is_absolute():
        raise ValueError('model lock path must be absolute')
    lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR | getattr(os, 'O_NOFOLLOW', 0), 0o600)
    with os.fdopen(lock_fd, 'w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        warm(settings['name'], settings, output)
        for repetition in range(1, args.repetitions + 1):
            for row in rows:
                stem = f"{repetition}-{row['id']}"
                case = output / stem
                case.mkdir()
                fixture_path = case / 'input.json'
                save_json(fixture_path, row)
                root = case / 'root'
                root.mkdir()
                fixture_date = datetime.datetime.now().astimezone().date().isoformat()
                started = time.monotonic()
                try:
                    run = subprocess.run([str(binary), str(fixture_path), str(root), str(case / 'replies.jsonl'),
                                          str(case / 'result.json')], cwd=ROOT, env=environment,
                                         capture_output=True, text=True, timeout=1800)
                    summary = {'exit': run.returncode, 'seconds': time.monotonic()-started,
                               'status': 'observed' if run.returncode == 0 else 'error', 'stderr': run.stderr[-4000:]}
                except subprocess.TimeoutExpired as error:
                    summary = {'status': 'timeout', 'seconds': time.monotonic()-started, 'error': str(error)}
                if (case / 'result.json').is_file():
                    observed = json.loads((case / 'result.json').read_text())
                    if datetime.datetime.now().astimezone().date().isoformat() != fixture_date and row['id'] in ('R1-04', 'R1-13'):
                        grading = {'status': 'NOT TESTED', 'reasons': ['fixture crossed local midnight']}
                    else:
                        grading = score(row, observed, str(root), fixture_date)
                else:
                    grading = {'status': 'FAIL', 'reasons': ['process timed out or failed before result']}
                summary['fixture_date'] = fixture_date
                summary['grading'] = grading
                save_json(case / 'summary.json', summary)
                with (output / 'cases.jsonl').open('a') as stream:
                    stream.write(json.dumps({'id': row['id'], 'repetition': repetition, **summary}, ensure_ascii=False) + '\n')
                    stream.flush(); os.fsync(stream.fileno())
                print(stem, summary['status'], flush=True)

if __name__ == '__main__':
    main()
