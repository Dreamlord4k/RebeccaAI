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
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / '.build'


def corpus():
    spec = importlib.util.spec_from_file_location('agent_fixtures', ROOT / 'scripts' / 'validate-agent-fixtures.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.load_corpus()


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
    records = corpus()
    start = time.monotonic()
    env = dict(os.environ, CLANG_MODULE_CACHE_PATH=str(BUILD / 'ModuleCache'), SWIFT_MODULE_CACHE_PATH=str(BUILD / 'ModuleCache'))
    with tempfile.TemporaryDirectory(prefix='agent-vault-', dir=BUILD) as temporary:
        vault = Path(temporary)
        if vault.is_symlink() or vault.resolve().parent != BUILD.resolve():
            raise ValueError('Unsafe temporary vault')
        env['REBECCAI_CHECK_DIR'] = str(vault)
        if args.mode == 'deterministic':
            command = ['xcrun', 'swift', 'build', '--package-path', str(ROOT), '--scratch-path', str(BUILD / 'swiftpm'),
                       '--cache-path', str(BUILD / 'swiftpm-cache'), '--config-path', str(BUILD / 'swiftpm-config'),
                       '--security-path', str(BUILD / 'swiftpm-security'), '--disable-sandbox', '-c', 'debug', '--product', 'RebeccAICoreChecks']
            build = subprocess.run(command, env=env, capture_output=True, text=True)
            if build.returncode:
                print(build.stderr[-4000:], file=sys.stderr)
                return 1
            check = subprocess.run([str(BUILD / 'swiftpm/out/Products/Debug/RebeccAICoreChecks')], env=env, capture_output=True, text=True)
            print(check.stdout.strip())
            if check.returncode:
                print(check.stderr.strip(), file=sys.stderr)
                return 1
        results = []
        for row in records:
            results.append({'id': row['id'], 'request': row['turns'], 'model': 'qwen3:8b' if args.mode == 'live' else 'stub',
                            'options': {}, 'seconds': 0, 'expected_route': row['expected_status'], 'actual_route': None,
                            'calls': [], 'status': 'not_tested', 'effect': 'not_checked',
                            'reason': 'Scenario-specific executor is not implemented'})
        report = {'mode': args.mode, 'duration_seconds': round(time.monotonic() - start, 3), 'cases': results}
        output = BUILD / args.report
        output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(f'NOT TESTED: {len(results)} scenario-specific cases; report: {output}')
    return 1


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
