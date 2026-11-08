#!/usr/bin/env python3
"""Live A/B for ThinkingMode on the seven dialogue scenarios."""
import argparse
import importlib.util
import json
import os
import re
import statistics
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / '.build'
PROBE = BUILD / 'model-comparison/thinking-dialogue-probe'
CORPUS = ROOT / 'tests/fixtures/model-comparison-corpus.jsonl'
CASES = ['28', '29', '30', '31', '32a', '32b', '33']
MODES = {'off': 'never', 'auto': 'auto', 'always': 'always'}


def load_metrics():
    spec = importlib.util.spec_from_file_location('dm', ROOT / 'scripts/dialogue_metrics.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def compile_probe():
    if PROBE.exists():
        return
    products = BUILD / 'swiftpm/out/Products/Debug'
    command = ['xcrun', 'swiftc', '-parse-as-library', '-I', str(products),
               str(ROOT / 'tests/AgentEvaluation/TransitionProbe.swift'),
               str(ROOT / 'tests/AgentEvaluation/ComparisonSupport.swift'),
               str(products / 'RebeccAICore.o'), '-o', str(PROBE)]
    subprocess.run(command, cwd=ROOT, check=True)


def corpus_inputs():
    values = {}
    for line in CORPUS.read_text().splitlines():
        row = json.loads(line)
        if row['id'] in CASES:
            values[row['id']] = [turn['text'] for turn in row['turns'] if turn['type'] == 'message']
    return values


def speech_score(answer, examples, metrics):
    check = metrics.inspect(answer, examples, [])
    words = re.findall(r'[^\W_]+', answer, re.UNICODE)
    sentences = [part for part in re.split(r'[.!?]+', answer) if part.strip()]
    russian = check['russian_heuristic']
    refusal = bool(re.search(r'\b(?:не могу|не буду|не умею|извини)\b', answer, re.I))
    appropriateness = 0 if not answer.strip() or not russian else (2 if len(words) >= 5 and not refusal else 1)
    character = 2 if russian and re.search(r'\b(?:я|меня|мне|ребекк|напарн|найт-сити|дело|погнали)\b', answer, re.I) else 1
    coherence = 2 if russian and len(sentences) >= 2 else (1 if russian else 0)
    return appropriateness + character + coherence, check


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--model', default='qwen3:8b')
    parser.add_argument('--output', default='.build/model-comparison/thinking-ab')
    args = parser.parse_args()
    output = ROOT / args.output
    if output.exists():
        raise SystemExit(f'output exists: {output}')
    output.mkdir(parents=True)
    compile_probe()
    inputs = corpus_inputs()
    metrics = load_metrics()
    manifest = json.loads((ROOT / 'characters/rebecca/manifest.json').read_text())
    examples = manifest.get('dialogueExamples') or []
    results = {}
    for mode, thinking in MODES.items():
        results[mode] = {}
        for case in CASES:
            samples = []
            for sample in range(5):
                case_dir = output / mode / case / str(sample + 1)
                case_dir.mkdir(parents=True, exist_ok=True)
                checkpoint = case_dir / 'answers.jsonl'
                env = dict(os.environ, REBECCAI_MODEL_NAME=args.model,
                           REBECCAI_CONTEXT_TOKENS='8192', REBECCAI_NUM_PREDICT_CHAT='512',
                           REBECCAI_NUM_PREDICT_ACTION='2048', REBECCAI_THINKING=thinking,
                           REBECCAI_TOP_P='0.95', REBECCAI_TOP_K='20' if args.model.startswith('qwen') else '64',
                           REBECCAI_ANSWER_CHECKPOINT=str(checkpoint),
                           REBECCAI_MODEL_CHECKPOINT=str(case_dir / 'model.jsonl'))
                completed = subprocess.run([str(PROBE), str(ROOT), str(sample), json.dumps(inputs[case])],
                                           cwd=ROOT, env=env, capture_output=True, text=True, timeout=900)
                if completed.returncode:
                    result = {'error': completed.stderr[-2000:], 'answers': [], 'thinking': []}
                else:
                    result = json.loads(completed.stdout)
                answers = result.get('answers') or []
                joined = ' / '.join(answers)
                score, check = speech_score(joined, examples, metrics)
                metrics_path = case_dir / 'model.jsonl.metrics.jsonl'
                metric_values = []
                if metrics_path.exists():
                    for line in metrics_path.read_text().splitlines():
                        if line.strip():
                            try: metric_values.append(json.loads(line))
                            except ValueError: pass
                total = [item.get('total_ms') for item in metric_values if isinstance(item.get('total_ms'), (int, float))]
                result.update({'speech_score': score, 'heuristic': check, 'total_ms': statistics.median(total) if total else None})
                (case_dir / 'result.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
                samples.append(result)
            results[mode][case] = samples
    summary = {'model': args.model, 'modes': {}}
    for mode in MODES:
        scores = [sample['speech_score'] for case in CASES for sample in results[mode][case]]
        latencies = [sample['total_ms'] for case in ('28', '31') for sample in results[mode][case]
                     if sample.get('total_ms') is not None]
        decisions = [value for case in CASES for sample in results[mode][case] for value in sample.get('thinking', [])]
        summary['modes'][mode] = {
            'speech_mean': round(statistics.mean(scores), 2) if scores else None,
            'speech_min': min(scores) if scores else None,
            'simple_latency_median_ms': round(statistics.median(latencies), 2) if latencies else None,
            'thinking_samples': len(decisions),
            'thinking_on': sum(1 for value in decisions if 'think=on' in value),
        }
    (output / 'summary.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
