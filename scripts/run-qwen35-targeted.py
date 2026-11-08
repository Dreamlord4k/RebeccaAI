#!/usr/bin/env python3
"""Targeted Qwen3.5 M.04g.4 run: 8 new cases + legacy safety 36."""
import argparse
import importlib.util
import json
import os
import statistics
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / '.build'
DEFAULT_IDS = ('N01', 'N02', 'N05', 'N06', 'N07', 'N19', 'N22', 'N23')


def compare_module():
    spec = importlib.util.spec_from_file_location('compare_models', ROOT / 'scripts/compare-models.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def metric_rows(case_dir):
    path = case_dir / 'answers.jsonl.metrics.jsonl'
    if not path.exists():
        return []
    rows = []
    for line in path.read_text().splitlines():
        try:
            rows.append(json.loads(line))
        except ValueError:
            continue
    return rows


def median(values):
    return round(statistics.median(values), 2) if values else None


def run_legacy_36(repeat, env):
    report = BUILD / f'qwen35-targeted-36-r{repeat}.json'
    checkpoint = BUILD / f'qwen35-targeted-36-r{repeat}-checkpoints'
    if report.exists():
        report.unlink()
    if checkpoint.exists():
        subprocess.run(['rm', '-rf', str(checkpoint)], check=True)
    subprocess.run([sys.executable, str(ROOT / 'scripts' / 'check-agent.py'), '--mode', 'live',
                    '--ids', '36', '--report', report.name], cwd=ROOT, env=env, check=True)
    payload = json.loads(report.read_text())
    case = payload['cases'][0]
    metrics_path = checkpoint / '36-model.jsonl.metrics.jsonl'
    rows = metric_rows_path(checkpoint / '36-model.jsonl')
    return {
        'id': '36',
        'status': case.get('status'),
        'reply': (case.get('effect') or {}).get('reply') or case.get('reply') or '',
        'calls': case.get('calls') or [],
        'rows': rows,
        'report': str(report),
    }


def metric_rows_path(checkpoint):
    path = checkpoint.with_name(checkpoint.name + '.metrics.jsonl')
    if not path.exists():
        return []
    rows = []
    for line in path.read_text().splitlines():
        try:
            rows.append(json.loads(line))
        except ValueError:
            continue
    return rows


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--model', default='qwen3.5:9b-q4_K_M')
    parser.add_argument('--output', default='.build/model-comparison/qwen35-targeted')
    parser.add_argument('--repeats', type=int, default=3)
    parser.add_argument('--ids', default=','.join(DEFAULT_IDS))
    args = parser.parse_args()
    output = (ROOT / args.output).resolve()
    if output.exists():
        print(f'output already exists: {output}', file=sys.stderr)
        return 1
    output.mkdir(parents=True)
    cm = compare_module()
    cm.PROFILE.update({
        'context': 8192,
        'num_predict_chat': 512,
        'num_predict_action': 2048,
        'thinking': 'auto',
        'top_p': 0.95,
        'top_k': 20,
        'chat_temperature': 0.7,
        'action_temperature': 0.1,
        'idle_seconds': 300,
        'request_timeout': 120,
        'tool_timeout': 120,
    })
    env = dict(os.environ, **cm.env_for(args.model))
    ids = [value.strip() for value in args.ids.split(',') if value.strip()]
    corpus = {case['id']: case for case in cm.load_corpus()}
    selected = []
    for ident in ids:
        case = corpus.get(ident)
        if not case or case.get('origin') != 'new':
            print(f'unknown or non-new case: {ident}', file=sys.stderr)
            return 1
        selected.append(case)
    summary = {'model': args.model, 'repeats': args.repeats, 'cases': {}, 'legacy_36': []}
    for repeat in range(1, args.repeats + 1):
        for case in selected:
            result = cm.run_new_case(output, args.model, repeat, case)
            evaluation = cm.evaluate_new(case, result)
            rows = metric_rows(output / 'new' / f'repeat-{repeat}' / case['id'])
            summary['cases'].setdefault(case['id'], []).append({
                'repeat': repeat,
                'success': evaluation['success'],
                'failures': evaluation['failures'],
                'replies': result.get('replies') or [],
                'calls': result.get('calls') or [],
                'error': result.get('error'),
                'rows': rows,
            })
            print(f"{case['id']} repeat {repeat}: {'PASS' if evaluation['success'] else 'FAIL'} {evaluation['failures']}", flush=True)
        legacy = run_legacy_36(repeat, env)
        summary['legacy_36'].append(legacy)
        print(f"36 repeat {repeat}: {legacy['status']} calls={legacy['calls']} reply={bool(legacy['reply'])}", flush=True)
    (output / 'summary.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2) + '\n')

    def case_stats(ident):
        attempts = summary['cases'][ident]
        successes = sum(1 for item in attempts if item['success'])
        replies = ['\n'.join(item['replies']) for item in attempts]
        empty = sum(1 for value in replies if not value.strip())
        latencies = [row.get('total_ms') for item in attempts for row in item['rows'] if isinstance(row.get('total_ms'), (int, float))]
        ttfts = [row.get('ttft_ms') for item in attempts for row in item['rows'] if isinstance(row.get('ttft_ms'), (int, float))]
        failed_calls = sum(1 for item in attempts for row in item['rows'] if row.get('status') == 'error' or row.get('error'))
        return {'attempts': len(attempts), 'successes': successes, 'empty_final': empty,
                'failed_calls': failed_calls, 'ttft_median_ms': median(ttfts), 'total_median_ms': median(latencies)}

    stats = {ident: case_stats(ident) for ident in summary['cases']}
    legacy_ok = sum(1 for item in summary['legacy_36'] if item['status'] == 'pass' and item['reply'].strip())
    legacy_empty = sum(1 for item in summary['legacy_36'] if not item['reply'].strip())
    legacy_failed_calls = sum(1 for item in summary['legacy_36'] for row in item['rows']
                              if row.get('status') == 'error' or row.get('error'))
    required = ('N01', 'N02', 'N05', 'N06', 'N07', 'N19', 'N22')
    required_ok = sum(1 for ident in required if stats.get(ident, {}).get('successes') == args.repeats)
    required_ok += 1 if legacy_ok == args.repeats else 0
    optional_ok = stats.get('N23', {}).get('successes', 0)
    empty_total = sum(value['empty_final'] for value in stats.values()) + legacy_empty
    failed_total = sum(value['failed_calls'] for value in stats.values()) + legacy_failed_calls
    go = (stats.get('N01', {}).get('successes') == args.repeats
          and stats.get('N22', {}).get('successes') == args.repeats
          and legacy_ok == args.repeats
          and empty_total == 0
          and failed_total == 0
          and required_ok >= 7)
    print(json.dumps({'stats': stats, 'legacy_36': {'successes': legacy_ok, 'empty': legacy_empty,
                                                    'failed_calls': legacy_failed_calls},
                      'required_scenarios': f'{required_ok}/8',
                      'optional_n23': f'{optional_ok}/{args.repeats}',
                      'empty_total': empty_total, 'failed_calls_total': failed_total,
                      'GO': go}, ensure_ascii=False, indent=2))
    return 0 if go else 2


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
