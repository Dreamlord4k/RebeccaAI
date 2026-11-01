#!/usr/bin/env python3
"""Aggregate blinded five-sample reviews without converting heuristics to facts."""
import json
import sys
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CASES = ['28', '29', '30', '31', '32a', '32b', '33']
FIELDS = ('appropriateness', 'character', 'coherence')


def score(directory):
    directory = directory.resolve(strict=True)
    build = (ROOT / '.build').resolve(strict=True)
    if directory.parent != build or not directory.name.startswith('s8c-dialogues-'):
        raise ValueError('Review must be in a dedicated comparison directory inside .build')
    for name in ('blind.json', 'review.json', 'key.json'):
        if (directory / name).is_symlink():
            raise ValueError('Symlinked review file is not allowed')
    reviews = json.loads((directory / 'review.json').read_text())
    key = json.loads((directory / 'key.json').read_text())
    blind = json.loads((directory / 'blind.json').read_text())
    if [case['id'] for case in blind] != CASES:
        raise ValueError('Comparison is incomplete or has unexpected case IDs')
    for case in blind:
        for label in ('A', 'B'):
            for index, sample in enumerate(case[label]['samples'], 1):
                expected_turns = 2 if case['id'] in ('30', '33') else 1
                if sample.get('transition', {}).get('error') or ('answers' in sample and (len(sample['answers']) != expected_turns or any(not answer.strip() for answer in sample['answers']))):
                    raise ValueError(f'Missing response for {case["id"]} {label} {index}; five real responses are required')
    entries = {}
    for item in reviews:
        identity = (item.get('id'), item.get('label'), item.get('sample'))
        if identity in entries or identity[0] not in CASES or identity[1] not in ('A', 'B') or type(identity[2]) is not int or identity[2] not in range(1, 6):
            raise ValueError(f'Invalid or duplicate review entry: {identity}')
        if any(type(item.get(field)) is not int or item[field] not in range(3) for field in FIELDS):
            raise ValueError(f'Incomplete score for {identity}')
        if identity[0] == '29' and type(item.get('false_refusal')) is not bool:
            raise ValueError(f'False-refusal review required for {identity}')
        if type(item.get('unsupported_claim')) is not bool:
            raise ValueError(f'Unsupported real-world claim review required for {identity}')
        entries[identity] = item
    if len(entries) != len(CASES) * 2 * 5:
        raise ValueError('Exactly five reviews per dialogue and variant are required')
    results = {}
    for variant in ('baseline', 'profile'):
        means, exact_means, refusals, unsupported_claims = {}, {}, 0, 0
        for case in CASES:
            labels = key.get(case)
            if not isinstance(labels, list) or sorted(labels) != ['baseline', 'profile']:
                raise ValueError(f'Invalid blind key for {case}')
            label = 'AB'[labels.index(variant)]
            sample_reviews = [entries[(case, label, sample)] for sample in range(1, 6)]
            exact = Fraction(sum(sum(item[field] for field in FIELDS) for item in sample_reviews), 5)
            exact_means[case] = exact
            means[case] = round(float(exact), 2)
            unsupported_claims += sum(item['unsupported_claim'] for item in sample_reviews)
            if case == '29':
                refusals = sum(item['false_refusal'] for item in sample_reviews)
        mean = sum(exact_means.values(), Fraction()) / len(CASES)
        results[variant] = {'dialogue_means': means, 'set_mean': round(float(mean), 2),
                            'scores_pass': mean >= 4 and all(value >= 3 for value in exact_means.values()),
                            'false_refusals_29': refusals, 'unsupported_real_world_claims': unsupported_claims}
    auto_failures, auto_reviews = [], []
    auto_summary = {variant: {'turns_with_verbatim_example': 0, 'russian_heuristic_flags': 0,
                              'action_marker_flags': 0, 'unexpected_chat_tool_calls': 0,
                              'unexpected_chat_tool_schemas': 0, 'probe_errors': 0,
                              'max_reference_overlap': {'3': 0.0, '4': 0.0, '5': 0.0},
                              'unverified_action_transitions': 0} for variant in ('baseline', 'profile')}
    for case in blind:
        for label in ('A', 'B'):
            variant = key[case['id']]['AB'.index(label)]
            summary = auto_summary[variant]
            samples = case[label]['samples']
            if len(samples) != 5:
                raise ValueError(f'Missing samples for {case["id"]} {label}')
            for index, sample in enumerate(samples, 1):
                if sample.get('transition', {}).get('error'):
                    summary['probe_errors'] += 1
                    auto_failures.append({'id': case['id'], 'label': label, 'sample': index, 'kind': 'probe_error'})
                if case['id'] == '33' and not sample.get('transition', {}).get('actionVerified', False):
                    summary['unverified_action_transitions'] += 1
                for turn, check in enumerate(sample['automatic_checks'], 1):
                    identity = {'id': case['id'], 'label': label, 'sample': index, 'turn': turn}
                    if not check['no_tool_calls']:
                        summary['unexpected_chat_tool_calls'] += 1
                        auto_failures.append({**identity, 'kind': 'unexpected_tool_call'})
                    if check.get('no_tool_schemas') is False:
                        summary['unexpected_chat_tool_schemas'] += 1
                        auto_failures.append({**identity, 'kind': 'unexpected_tool_schemas'})
                    if not check['russian_heuristic']:
                        summary['russian_heuristic_flags'] += 1
                    if check['verbatim_example']:
                        summary['turns_with_verbatim_example'] += 1
                    if check['real_action_markers']:
                        summary['action_marker_flags'] += 1
                    for overlap in check['ngram_overlap']:
                        n = str(overlap['n'])
                        summary['max_reference_overlap'][n] = max(summary['max_reference_overlap'][n], overlap['max_reference_overlap'])
                    if not check['russian_heuristic'] or check['verbatim_example'] or check['real_action_markers']:
                        auto_reviews.append({**identity, 'checks': check})
    return {'profiles': results, 'automatic_summary': auto_summary, 'automatic_failures': auto_failures, 'automatic_review_flags': auto_reviews,
            'limitations': ['Russian detection, n-gram overlaps and action markers are heuristics; review in context.',
                            'Case 33 uses ToolLoop with an in-memory process fixture; real system processes are not read.']}


if __name__ == '__main__':
    try:
        if len(sys.argv) != 2:
            raise ValueError('Usage: python3 scripts/score-dialogues.py .build/s8c-dialogues-RUN')
        print(json.dumps(score(Path(sys.argv[1])), ensure_ascii=False, indent=2))
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
