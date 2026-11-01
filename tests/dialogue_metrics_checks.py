#!/usr/bin/env python3
"""Exercise rotation, heuristics and the five-sample acceptance calculation."""
import importlib.util
import json
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / 'scripts'))
from dialogue_metrics import inspect, render_profile

spec = importlib.util.spec_from_file_location('score_dialogues', ROOT / 'scripts' / 'score-dialogues.py')
scorer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scorer)

examples = [{'user': f'вопрос {i}', 'assistant': f'уникальный пример номер {i} слова', 'technique': f'приём номер {i}'} for i in range(5)]
manifest = {'speechStyle': 'тест', 'conversationGuidance': 'тест', 'dialogueExamples': examples}
first = render_profile(manifest, 0)
second = render_profile(manifest, 1)
assert 'приём номер 0' in first and 'приём номер 2' not in first
assert 'приём номер 0' not in second and 'приём номер 2' in second
assert 'уникальный пример номер' not in first
assert 'перефразируй, не копируй' in first
copied = inspect('Уникальный пример номер 0 слова', examples, [])
assert copied['russian_heuristic'] and copied['no_tool_calls'] and copied['verbatim_example']
assert copied['ngram_overlap'][0]['max_reference_overlap'] == 1
assert inspect('Я открыла файл', examples, [])['real_action_markers']
assert not inspect('Я не открыла файл', examples, [])['real_action_markers']
assert not inspect('Я открыла дверь и вышла на крышу', examples, [])['real_action_markers']
assert not inspect('Вчера я гуляла под неоновым дождём', examples, [])['real_action_markers']
assert inspect('Ты всегда слушаешь рок', examples, [])['real_action_markers']
assert not inspect('Hello there friend', examples, [])['russian_heuristic']
assert not inspect('Привет', examples, [{'function': {'name': 'run_shell'}}])['no_tool_calls']

build = ROOT / '.build'
build.mkdir(exist_ok=True)
if build.is_symlink():
    raise ValueError('Unsafe test directory')
with tempfile.TemporaryDirectory(prefix='s8c-dialogues-test-', dir=build) as path:
    directory = Path(path)
    cases = scorer.CASES
    key = {case: ['baseline', 'profile'] for case in cases}
    checks = inspect('Привет, как дела?', examples, [])
    blind = [{'id': case, 'A': {'samples': [{'automatic_checks': [checks]} for _ in range(5)]},
              'B': {'samples': [{'automatic_checks': [checks]} for _ in range(5)]}} for case in cases]
    review = []
    for case in cases:
        for label in ('A', 'B'):
            for sample in range(1, 6):
                # One weak dialogue must fail even when the overall mean exceeds four.
                values = (0, 1, 1) if label == 'B' and case == '32b' else (2, 2, 1)
                review.append({'id': case, 'label': label, 'sample': sample, 'appropriateness': values[0],
                               'character': values[1], 'coherence': values[2], 'false_refusal': False if case == '29' else None,
                               'unsupported_claim': False})
    for name, value in [('key.json', key), ('blind.json', blind), ('review.json', review)]:
        (directory / name).write_text(json.dumps(value))
    result = scorer.score(directory)
    assert result['profiles']['baseline']['scores_pass']
    assert result['profiles']['profile']['set_mean'] >= 4 and not result['profiles']['profile']['scores_pass']
    blind[0]['A']['samples'][0]['answers'] = ['']
    (directory / 'blind.json').write_text(json.dumps(blind))
    try:
        scorer.score(directory)
        raise AssertionError('Missing response was accepted')
    except ValueError:
        pass
    blind[0]['A']['samples'][0].pop('answers')
    (directory / 'blind.json').write_text(json.dumps(blind))
    review.pop()
    (directory / 'review.json').write_text(json.dumps(review))
    try:
        scorer.score(directory)
        raise AssertionError('Incomplete reviews were accepted')
    except ValueError:
        pass
print('PASS: dialogue rotation, automatic flags and score thresholds')
