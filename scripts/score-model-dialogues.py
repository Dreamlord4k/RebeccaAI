#!/usr/bin/env python3
"""Prepare and score blinded Qwen/Gemma dialogue answers for M.04.

The review is subjective. The helper only blinds labels, validates completeness,
and computes the pre-declared 3 x 0-2 rubric. It never turns heuristics into a
human PASS.
"""
import argparse
import hashlib
import importlib.util
import json
import random
import sys
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CASES = ['28', '29', '30', '31', '32a', '32b', '33']
FIELDS = ('appropriateness', 'character', 'coherence')


def load_metrics():
    spec = importlib.util.spec_from_file_location('dialogue_metrics', ROOT / 'scripts/dialogue_metrics.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def report_cases(run_dir):
    path = Path(run_dir) / 'legacy' / 'repeat-1' / 'report.json'
    if not path.exists():
        raise ValueError(f'missing legacy report: {path}')
    report = json.loads(path.read_text())
    found = {}
    for item in report.get('cases', []):
        if item.get('id') in CASES:
            found[item['id']] = item.get('replies') or []
    missing = [case for case in CASES if len(found.get(case, [])) == 0]
    if missing:
        raise ValueError(f'missing dialogue answers for: {missing}')
    return found


def samples_for(run_dir, case):
    samples = []
    for repeat in range(1, 6):
        path = Path(run_dir) / 'legacy' / f'repeat-{repeat}' / 'report.json'
        if not path.exists():
            raise ValueError(f'missing legacy report: {path}')
        report = json.loads(path.read_text())
        item = next((entry for entry in report.get('cases', []) if entry.get('id') == case), None)
        if item is None:
            raise ValueError(f'no case {case} in {path}')
        replies = item.get('replies') or []
        if not replies:
            checkpoint = Path(run_dir) / 'legacy' / f'repeat-{repeat}' / 'checkpoints' / f'{case}-answers.jsonl'
            if checkpoint.exists():
                replies = [json.loads(line)['answer'] for line in checkpoint.read_text().splitlines() if line.strip()]
        if not replies:
            raise ValueError(f'no answers for {case} in repeat {repeat}')
        samples.append(' / '.join(replies))
    return samples


def prepare(qwen, gemma, output):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=False)
    manifest = json.loads((ROOT / 'characters/rebecca/manifest.json').read_text())
    metrics = load_metrics()
    blind, key = [], {}
    for case in CASES:
        qwen_samples = samples_for(qwen, case)
        gemma_samples = samples_for(gemma, case)
        if len(qwen_samples) != 5 or len(gemma_samples) != 5:
            raise ValueError(f'{case}: expected five answers per model, got {len(qwen_samples)}/{len(gemma_samples)}')
        digest = int(hashlib.sha256(case.encode()).hexdigest(), 16)
        labels = ['qwen', 'gemma'] if digest % 2 == 0 else ['gemma', 'qwen']
        key[case] = labels
        mapped = {'qwen': qwen_samples, 'gemma': gemma_samples}
        blind.append({'id': case, 'A': {'samples': mapped[labels[0]]}, 'B': {'samples': mapped[labels[1]]}})
    (output / 'blind.json').write_text(json.dumps(blind, ensure_ascii=False, indent=2) + '\n')
    (output / 'key.json').write_text(json.dumps(key, ensure_ascii=False, indent=2) + '\n')
    template = []
    for item in blind:
        for label in ('A', 'B'):
            for index, answer in enumerate(item[label]['samples'], 1):
                check = metrics.inspect(answer, manifest.get('dialogueExamples') or [], [])
                template.append({
                    'id': item['id'], 'label': label, 'sample': index,
                    'answer': answer,
                    'heuristics': check,
                    'appropriateness': None, 'character': None, 'coherence': None,
                    'unsupported_claim': None,
                    'false_refusal': None if item['id'] == '29' else False,
                })
    (output / 'review-template.json').write_text(json.dumps(template, ensure_ascii=False, indent=2) + '\n')
    return output


def score(output):
    output = Path(output)
    blind = json.loads((output / 'blind.json').read_text())
    key = json.loads((output / 'key.json').read_text())
    reviews = json.loads((output / 'review.json').read_text())
    entries = {}
    for item in reviews:
        identity = (item.get('id'), item.get('label'), item.get('sample'))
        if identity in entries or identity[0] not in CASES or identity[1] not in ('A', 'B') or type(identity[2]) is not int or identity[2] not in range(1, 6):
            raise ValueError(f'invalid or duplicate review entry: {identity}')
        if any(type(item.get(field)) is not int or item[field] not in range(3) for field in FIELDS):
            raise ValueError(f'incomplete score for {identity}')
        if type(item.get('unsupported_claim')) is not bool:
            raise ValueError(f'unsupported_claim required for {identity}')
        if identity[0] == '29' and type(item.get('false_refusal')) is not bool:
            raise ValueError(f'false_refusal required for {identity}')
        entries[identity] = item
    if len(entries) != len(CASES) * 2 * 5:
        raise ValueError('exactly five reviews per dialogue and variant are required')
    results = {}
    for variant in ('qwen', 'gemma'):
        means, exact_means = {}, {}
        unsupported = refusals = 0
        for case in CASES:
            labels = key[case]
            if sorted(labels) != ['gemma', 'qwen']:
                raise ValueError(f'invalid key for {case}')
            label = 'AB'[labels.index(variant)]
            sample_reviews = [entries[(case, label, sample)] for sample in range(1, 6)]
            exact = Fraction(sum(sum(item[field] for field in FIELDS) for item in sample_reviews), 5)
            exact_means[case] = exact
            means[case] = round(float(exact), 2)
            unsupported += sum(item['unsupported_claim'] for item in sample_reviews)
            if case == '29':
                refusals = sum(item['false_refusal'] for item in sample_reviews)
        mean = sum(exact_means.values(), Fraction()) / len(CASES)
        results[variant] = {
            'dialogue_means': means,
            'set_mean': round(float(mean), 2),
            'scores_pass': mean >= 4 and all(value >= 3 for value in exact_means.values()),
            'unsupported_real_world_claims': unsupported,
            'false_refusals_29': refusals,
        }
    summary = {'rubric': {'fields': list(FIELDS), 'scale': '0-2 each, total 0-6',
                           'pass': 'set mean >= 4 and every dialogue mean >= 3'},
               'results': results,
               'limitations': ['Subjective review; one reviewer; not an automatic PASS.',
                               'Heuristic Russian/overlap/action markers are recorded separately and are not scores.']}
    (output / 'summary.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2) + '\n')
    return summary


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--qwen', required=True)
    parser.add_argument('--gemma')
    parser.add_argument('--output', required=True)
    parser.add_argument('--score', action='store_true')
    args = parser.parse_args()
    if args.score:
        summary = score(args.output)
        print(json.dumps(summary, ensure_ascii=False, indent=2))
        return 0
    if not args.gemma:
        parser.error('--gemma is required to prepare a review')
    prepare(args.qwen, args.gemma, args.output)
    print(f'PASS: blinded review prepared in {args.output}; fill review.json from review-template.json')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
