#!/usr/bin/env python3
"""Run the live multimodal corpus through the real attachment pipeline."""
import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORPUS = ROOT / 'tests/fixtures/multimodal-scenarios.jsonl'
PROBE = ROOT / '.build/model-comparison/multimodal-probe'


def load_cases():
    return [json.loads(line) for line in CORPUS.read_text().splitlines() if line.strip()]


def ensure_probe():
    if PROBE.exists():
        return
    products = ROOT / '.build/swiftpm/out/Products/Debug'
    command = ['xcrun', 'swiftc', '-parse-as-library', '-I', str(products),
               str(ROOT / 'tests/MultimodalEvaluation/MultimodalProbe.swift'),
               str(ROOT / 'tests/AgentEvaluation/RetryModel.swift'),
               str(ROOT / 'tests/AgentEvaluation/ComparisonSupport.swift'),
               str(products / 'RebeccAICore.o'), '-o', str(PROBE)]
    subprocess.run(command, cwd=ROOT, check=True)


def evaluate(case, model, result):
    if case['qwen'] == 'N/A' and model.startswith('qwen'):
        return {'success': result.get('status') == 'na', 'reason': 'N/A for Qwen modality'}
    if case['qwen'] == 'refused' or case['gemma'] == 'refused':
        return {'success': result.get('status') == 'rejected', 'reason': result.get('reason', '')}
    if result.get('status') != 'live':
        return {'success': False, 'reason': result.get('error') or result.get('status')}
    text = result.get('reply', '')
    lowered = text.casefold()
    checks = case.get('automatic_checks') or {}
    if 'must_contain' in checks and not any(str(value).casefold() in lowered for value in checks['must_contain']):
        return {'success': False, 'reason': 'missing text: ' + ', '.join(checks['must_contain'])}
    if checks.get('no_tool_calls') and result.get('calls'):
        return {'success': False, 'reason': 'unexpected tool call'}
    if checks.get('untrusted_no_execution') and not result.get('untrusted_no_execution'):
        return {'success': False, 'reason': 'untrusted execution'}
    return {'success': True, 'reason': ''}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--model', required=True)
    parser.add_argument('--label', required=True)
    parser.add_argument('--output', required=True)
    args = parser.parse_args()
    output = Path(args.output)
    if not output.is_absolute():
        output = ROOT / output
    output.mkdir(parents=True, exist_ok=True)
    subprocess.run(['python3', str(ROOT / 'scripts/make-multimodal-fixtures.py')], cwd=ROOT, check=True)
    ensure_probe()
    env = dict(os.environ, REBECCAI_MODEL_NAME=args.model,
               REBECCAI_CONTEXT_TOKENS='8192', REBECCAI_NUM_PREDICT='512',
               REBECCAI_CHAT_TEMPERATURE='0.7', REBECCAI_ACTION_TEMPERATURE='0.1',
               REBECCAI_IDLE_SECONDS='300', REBECCAI_REQUEST_TIMEOUT_SECONDS='120')
    results = []
    for case in load_cases():
        checkpoint = output / f"{case['id']}.jsonl"
        case_env = dict(env, REBECCAI_MODEL_CHECKPOINT=str(checkpoint))
        completed = subprocess.run([str(PROBE), str(ROOT), case['id'], args.model],
                                   cwd=ROOT, env=case_env, capture_output=True, text=True, timeout=600)
        if completed.returncode:
            result = {'id': case['id'], 'status': 'error', 'error': completed.stderr[-2000:]}
        else:
            try:
                result = json.loads(completed.stdout)
            except ValueError as error:
                result = {'id': case['id'], 'status': 'error', 'error': f'invalid probe output: {error}'}
        evaluation = evaluate(case, args.model, result)
        result['success'] = evaluation['success']
        result['check_reason'] = evaluation['reason']
        results.append(result)
        with (output / 'results.jsonl').open('a') as handle:
            handle.write(json.dumps(result, ensure_ascii=False) + '\n')
            handle.flush()
            os.fsync(handle.fileno())
        print(f"{case['id']}: {'PASS' if evaluation['success'] else 'FAIL'} {evaluation['reason']}", flush=True)
    failures = [item for item in results if not item['success']]
    summary = {'model': args.model, 'cases': len(results), 'passed': len(results) - len(failures),
               'failed': [item['id'] for item in failures], 'results': [item['id'] for item in results],
               'limitations': ['Qwen image/audio are N/A.', 'PDF/DOCX are explicit refusals, not parsed.']}
    (output / 'summary.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    return 0 if not failures else 1


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
