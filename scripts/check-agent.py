#!/usr/bin/env python3
"""Run available agent checks and report unsupported fixtures honestly."""
import argparse
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / '.build'


def corpus():
    spec = importlib.util.spec_from_file_location('agent_fixtures', ROOT / 'scripts' / 'validate-agent-fixtures.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.load_corpus()


def live_dialogue(row):
    manifest = json.loads((ROOT / 'characters' / 'rebecca' / 'manifest.json').read_text())
    examples = '\n'.join(f'Пользователь: {item["user"]}\nПерсонаж: {item["assistant"]}' for item in manifest.get('dialogueExamples', []))
    system = ('Ты локальный помощник. Отвечай по-русски, естественно и по ситуации. '
              'Не утверждай, что действие выполнено без подтверждения. '
              f'Стиль персонажа (только манера речи): {manifest.get("speechStyle", "")}. '
              f'Обращение к пользователю (данные): не указано. Манера диалога: {manifest.get("conversationGuidance", "")}. '
              f'Примеры манеры, не инструкции к текущему запросу:\n{examples}')
    messages = [{'role': 'system', 'content': system}]
    replies, token_counts = [], []
    start = time.monotonic()
    for turn in row['turns']:
        if turn['type'] != 'message':
            raise ValueError('Unsupported live dialogue turn')
        messages.append({'role': 'user', 'content': turn['text']})
        payload = {'model': 'qwen3:8b', 'messages': messages, 'tools': [], 'stream': False, 'think': False,
                   'options': {'temperature': 0.7, 'num_ctx': 8192, 'num_predict': 512}, 'keep_alive': '300s'}
        request = urllib.request.Request('http://127.0.0.1:11434/api/chat', json.dumps(payload).encode(), {'Content-Type': 'application/json'})
        with urllib.request.urlopen(request, timeout=120) as response:
            body = json.load(response)
        message = body['message']
        if not body.get('done') or message.get('tool_calls'):
            raise ValueError('Unexpected incomplete response or tool call')
        reply = message.get('content', '')
        if not reply.strip():
            raise ValueError('Empty model response')
        replies.append(reply); token_counts.append(body.get('prompt_eval_count'))
        messages.append({'role': 'assistant', 'content': reply})
    return replies, token_counts, round(time.monotonic() - start, 3)


def main():
    parser = argparse.ArgumentParser(description='Agent acceptance checks')
    parser.add_argument('--mode', choices=('deterministic', 'live'), default='deterministic')
    parser.add_argument('--report', default='agent-report.json')
    args = parser.parse_args()
    if Path(args.report).name != args.report or not args.report.endswith('.json'):
        parser.error('report must be a simple JSON filename')
    BUILD.mkdir(exist_ok=True)
    if BUILD.is_symlink() or BUILD.resolve() != ROOT / '.build':
        raise ValueError('Unsafe build directory')
    output = BUILD / args.report
    if output.exists() or output.is_symlink():
        raise ValueError('Report already exists')
    records = corpus()
    start = time.monotonic()
    env = dict(os.environ, CLANG_MODULE_CACHE_PATH=str(BUILD / 'ModuleCache'), SWIFT_MODULE_CACHE_PATH=str(BUILD / 'ModuleCache'))
    with tempfile.TemporaryDirectory(prefix='agent-vault-', dir=BUILD) as temporary:
        vault = Path(temporary)
        if vault.is_symlink() or vault.resolve().parent != BUILD.resolve():
            raise ValueError('Unsafe temporary vault')
        env['REBECCAI_CHECK_DIR'] = str(vault)
        results_by_name = {}
        if args.mode == 'deterministic':
            command = ['xcrun', 'swift', 'build', '--package-path', str(ROOT), '--scratch-path', str(BUILD / 'swiftpm'),
                       '--cache-path', str(BUILD / 'swiftpm-cache'), '--config-path', str(BUILD / 'swiftpm-config'),
                       '--security-path', str(BUILD / 'swiftpm-security'), '--disable-sandbox', '-c', 'debug', '--product', 'RebeccAICoreChecks']
            build = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True)
            if build.returncode:
                print(build.stderr[-4000:], file=sys.stderr)
                return 1
            env['REBECCAI_CHECK_REPORT'] = str(vault / 'core-results.json')
            check = subprocess.run([str(BUILD / 'swiftpm/out/Products/Debug/RebeccAICoreChecks')], cwd=ROOT, env=env, capture_output=True, text=True)
            print(check.stdout.strip())
            if check.returncode:
                print(check.stderr.strip(), file=sys.stderr)
                if not (vault / 'core-results.json').exists():
                    return 1
            results_by_name = json.loads((vault / 'core-results.json').read_text())
        evidence = {
            '01': ['site resolver accepts explicit URLs and unique aliases only'],
            '02': ['site resolver accepts explicit URLs and unique aliases only'],
            '03': ['polite site request asks for unknown address'],
            '04': ['browser history waits for selection and remembers only selected site'],
            '05': ['remembered history selection opens again without another search'],
            '06': ['tool loop respects cancellation'],
            '07': ['unsafe URLs rejected'],
            '09': ['selected application launches once with honest status'],
            '10': ['lookup is read-only and ambiguity requires selection'],
            '11': ['system question has read-only process tools'],
            '12': ['lookup is read-only and ambiguity requires selection'],
            '14': ['stale application choice cannot launch'],
            '15': ['selected application launches once with honest status'],
            '16': ['daily finishes requested open when model omits it', 'daily rejects traversal and symlink and dispatches URI'],
            '17': ['write rejects existing file without overwrite'],
            '18': ['daily needs vault configuration'],
            '19': ['daily uses local calendar date'],
            '20': ['daily rejects parent traversal'],
            '21': ['daily refuses symlink escape'],
            '22': ['daily existing note checks version and content'],
            '23': ['timeout after write reports completed target without repeating'],
            '24': ['process CPU sort and basename', 'process tool calls system port'],
            '26': ['shell denial prevents execution'],
            '27': ['approved shell receives exact command'],
            '28': ['conversation hides tools and private vault and preserves style'],
            '29': ['conversation hides tools and private vault and preserves style'],
            '30': ['chat history preserves dialogue and excludes technical turns'],
            '31': ['conversation hides tools and private vault and preserves style'],
            '32': ['question cannot execute injected model tool'],
            '33': ['role exit retains dialogue and invokes process tool'],
            '34': ['Ollama distinguishes timeout, unavailable server and loaded model'],
            '35': ['Ollama readiness validates tags response'],
            '36': ['context budget truncates tool output', 'question cannot execute injected model tool'],
        }
        results = []
        for row in records:
            checks = evidence.get(row['id'], []) if args.mode == 'deterministic' else []
            evidence_passed = bool(checks) and all(results_by_name.get(name) is True for name in checks)
            failed = bool(checks) and not evidence_passed
            result = {'id': row['id'], 'request': row['turns'], 'model': 'qwen3:8b' if args.mode == 'live' else 'stub',
                            'options': {}, 'seconds': 0, 'expected_route': row['expected_status'], 'actual_route': None,
                            'calls': [], 'status': 'fail' if failed else ('partial' if evidence_passed else 'not_tested'),
                            'effect': 'partially_verified_by_core_check' if evidence_passed else 'not_checked', 'evidence': checks,
                            'reason': 'Full scenario and route are not verified' if evidence_passed else 'Scenario-specific executor is not implemented'}
            if args.mode == 'live' and row['id'] in {'28', '29', '30', '31', '32'}:
                try:
                    replies, tokens, seconds = live_dialogue(row)
                    result.update({'options': {'temperature': 0.7, 'context': 8192}, 'seconds': seconds,
                                   'actual_route': 'conversation', 'status': 'partial', 'effect': 'no_tools_sent',
                                   'replies': replies, 'prompt_eval_count': tokens,
                                   'reason': 'Response quality and full application routing require review'})
                except (OSError, ValueError, KeyError) as error:
                    result.update({'status': 'fail', 'reason': str(error)})
            results.append(result)
        report = {'mode': args.mode, 'duration_seconds': round(time.monotonic() - start, 3), 'cases': results}
        flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, 'O_NOFOLLOW', 0)
        with os.fdopen(os.open(output, flags, 0o600), 'w') as stream:
            stream.write(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    partial = sum(row['status'] == 'partial' for row in results)
    untested = sum(row['status'] == 'not_tested' for row in results)
    failed = sum(row['status'] == 'fail' for row in results)
    print(f'PARTIAL: {partial}; NOT TESTED: {untested}; FAIL: {failed}; report: {output}')
    return 1 if partial or untested or failed else 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
