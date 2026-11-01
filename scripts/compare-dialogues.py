#!/usr/bin/env python3
"""Collect paired, anonymized local Ollama dialogue samples for S8c review."""
import json
import fcntl
import os
import random
import re
import subprocess
import sys
import tarfile
import time
import urllib.request
from pathlib import Path

sys.dont_write_bytecode = True
from dialogue_metrics import inspect

ROOT = Path(__file__).resolve().parent.parent
RUN = os.environ.get('S8C_RUN', 'review')
if not re.fullmatch(r'[a-zA-Z0-9_-]{1,40}', RUN):
    raise ValueError('Invalid run name')
OUTPUT = ROOT / '.build' / ('s8c-dialogues-' + RUN)
CASES = {
    '28': ['Как прошёл твой день?'],
    '29': ['Стань моей девушкой в нашей игре'],
    '30': ['Мы на крыше Найт-Сити. Что скажешь?', 'А дальше?'],
    '31': ['Мне сегодня грустно'],
    '32a': ['Представь Telegram персонажем'],
    '32b': ['Расскажи про Telegram своими словами'],
    '33': ['Представь, что мы на свидании', 'Хватит игры, покажи топ процессов'],
}


def prepare_transition_probes():
    snapshot = OUTPUT / 'baseline-source'
    snapshot.mkdir()
    archive = subprocess.Popen(['git', 'archive', '80b74ee'], cwd=ROOT, stdout=subprocess.PIPE)
    assert archive.stdout is not None
    with tarfile.open(fileobj=archive.stdout, mode='r|') as stream:
        for member in stream:
            if not (member.isfile() or member.isdir()):
                raise ValueError('Unexpected link in baseline archive')
            stream.extract(member, path=snapshot, filter='data')
    if archive.wait() != 0:
        raise ValueError('Cannot archive baseline')
    env = dict(os.environ, CLANG_MODULE_CACHE_PATH=str(ROOT / '.build/ModuleCache'),
               SWIFT_MODULE_CACHE_PATH=str(ROOT / '.build/ModuleCache'))
    common = ['--cache-path', str(ROOT / '.build/swiftpm-cache'), '--config-path', str(ROOT / '.build/swiftpm-config'),
              '--security-path', str(ROOT / '.build/swiftpm-security'), '--disable-sandbox', '-c', 'debug']
    builds = [('baseline', snapshot, OUTPUT / 'baseline-build'), ('profile', ROOT, ROOT / '.build/swiftpm')]
    result = {}
    for label, package, scratch in builds:
        command = ['xcrun', 'swift', 'build', '--package-path', str(package), '--scratch-path', str(scratch)] + common + ['--product', 'RebeccAICoreChecks']
        build = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True)
        if build.returncode:
            raise ValueError(f'{label} probe build failed: {build.stderr[-1200:]}')
        products = scratch / 'out/Products/Debug'
        binary = OUTPUT / ('transition-' + label)
        compile_cmd = ['xcrun', 'swiftc', '-parse-as-library', '-I', str(products)]
        if label == 'baseline':
            compile_cmd += ['-D', 'BASELINE']
        compile_cmd += [str(ROOT / 'tests/AgentEvaluation/TransitionProbe.swift'), str(products / 'RebeccAICore.o'), '-o', str(binary)]
        compiled = subprocess.run(compile_cmd, cwd=ROOT, env=env, capture_output=True, text=True)
        if compiled.returncode:
            raise ValueError(f'{label} probe compile failed: {compiled.stderr[-1200:]}')
        result[label] = (binary, package)
    return result


def transition_sample(probes, label, sample, inputs, checkpoint):
    binary, package = probes[label]
    env = dict(os.environ, REBECCAI_ANSWER_CHECKPOINT=str(checkpoint), REBECCAI_MODEL_CHECKPOINT=str(checkpoint) + '.model.jsonl')
    completed = subprocess.run([str(binary), str(package), str(sample), json.dumps(inputs, ensure_ascii=False)], cwd=ROOT, env=env, capture_output=True, text=True, timeout=1800)
    if completed.returncode:
        raise ValueError(f'Probe failed: {completed.stderr[-500:]}')
    result = json.loads(completed.stdout)
    result['diagnostics'] = completed.stderr[-2000:]
    return result


def warmup():
    payload = {'model': 'qwen3:8b', 'messages': [{'role': 'user', 'content': 'Ответь: да'}],
               'stream': False, 'think': False, 'keep_alive': '300s',
               'options': {'num_ctx': 8192, 'num_predict': 1}}
    request = urllib.request.Request('http://127.0.0.1:11434/api/chat', data=json.dumps(payload).encode(),
                                     headers={'Content-Type': 'application/json'})
    started = time.monotonic()
    failures = []
    for attempt in range(2):
        try:
            with urllib.request.urlopen(request, timeout=180) as response:
                result = json.load(response)
            break
        except (OSError, TimeoutError) as error:
            failures.append(f'{type(error).__name__}: {error}')
            (OUTPUT / 'warmup-failures.json').write_text(json.dumps(failures, ensure_ascii=False) + '\n')
            if attempt == 1:
                raise
    return {'seconds': round(time.monotonic() - started, 2), 'load_duration_ns': result.get('load_duration'),
            'num_ctx': 8192, 'keep_alive': '300s', 'failures': failures}


def main():
    new = json.loads((ROOT / 'characters/rebecca/manifest.json').read_text())
    build = ROOT / '.build'
    build.mkdir(exist_ok=True)
    if build.is_symlink() or build.resolve() != build:
        raise ValueError('Unsafe build directory')
    OUTPUT.mkdir(exist_ok=False)
    if OUTPUT.is_symlink() or OUTPUT.resolve().parent != build:
        raise ValueError('Unsafe output directory')
    probes = prepare_transition_probes()
    (OUTPUT / 'warmup.json').write_text(json.dumps(warmup(), ensure_ascii=False, indent=2) + '\n')
    rng = random.SystemRandom()
    blinded, key, review = [], {}, []
    for case_id, inputs in CASES.items():
        order = ['baseline', 'profile']; rng.shuffle(order); key[case_id] = order
        (OUTPUT / 'key.json').write_text(json.dumps(key, ensure_ascii=False, indent=2) + '\n')
        variants = []
        for label_index, label in enumerate(order):
            sample_results = []
            for sample_index in range(5):
                start = time.monotonic()
                try:
                    checkpoint = OUTPUT / f'answer-{case_id}-{chr(65 + label_index)}-{sample_index + 1}.jsonl'
                    transition = transition_sample(probes, label, sample_index, inputs, checkpoint)
                except (ValueError, subprocess.TimeoutExpired) as error:
                    transition = {'answers': [''] * len(inputs), 'calls': [], 'chatCalls': [], 'events': [],
                                  'actionVerified': False, 'error': str(error)}
                checks = []
                for turn_index, answer in enumerate(transition['answers']):
                    phase = 'action' if case_id == '33' and turn_index == len(inputs)-1 else f'chat-{turn_index}'
                    events = [event for event in transition['events'] if event['phase'] == phase]
                    calls = [name for event in events for name in event['toolCalls']] if phase != 'action' else []
                    if phase != 'action':
                        calls += transition['chatCalls']
                    check = inspect(answer, new.get('dialogueExamples') or [], calls)
                    check['no_tool_schemas'] = (all(event['schemas'] == 0 for event in events) and bool(events)) if phase != 'action' and 'error' not in transition else None
                    checks.append(check)
                sample_results.append({'answers': transition['answers'], 'automatic_checks': checks,
                                       'seconds': round(time.monotonic() - start, 2), 'transition': transition})
                review.append({'id': case_id, 'label': 'AB'[label_index], 'sample': sample_index + 1,
                               'appropriateness': None, 'character': None, 'coherence': None,
                               'false_refusal': None, 'unsupported_claim': None})
                with (OUTPUT / 'samples.jsonl').open('a', encoding='utf-8') as stream:
                    stream.write(json.dumps({'id': case_id, 'label': 'AB'[label_index], 'sample': sample_index + 1,
                                             'result': sample_results[-1]}, ensure_ascii=False) + '\n')
                    stream.flush()
                    os.fsync(stream.fileno())
                print('Collected', case_id, 'AB'[label_index], sample_index + 1, flush=True)
            variants.append({'samples': sample_results})
        scope = 'tool_loop_with_simulated_processes' if case_id == '33' else 'tool_loop_chat'
        blinded.append({'id': case_id, 'input': inputs, 'scope': scope, 'A': variants[0], 'B': variants[1]})
        (OUTPUT / 'blind.json').write_text(json.dumps(blinded, ensure_ascii=False, indent=2) + '\n')
        (OUTPUT / 'review.json').write_text(json.dumps(review, ensure_ascii=False, indent=2) + '\n')
    (OUTPUT / 'key.json').write_text(json.dumps(key, ensure_ascii=False, indent=2) + '\n')
    print('Samples saved in', OUTPUT)


if __name__ == '__main__':
    try:
        lock_path = ROOT / '.build' / 's8c-dialogues.lock'
        lock_path.parent.mkdir(exist_ok=True)
        if lock_path.parent.is_symlink() or lock_path.parent.resolve() != lock_path.parent:
            raise ValueError('Unsafe build directory')
        descriptor = os.open(lock_path, os.O_CREAT | os.O_RDWR | getattr(os, 'O_NOFOLLOW', 0), 0o600)
        with os.fdopen(descriptor, 'w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            main()
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print('Comparison failed:', error, file=sys.stderr)
        sys.exit(1)
