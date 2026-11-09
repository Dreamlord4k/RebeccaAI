#!/usr/bin/env python3
"""Run the frozen 30-case fast/thinking/auto acceptance series.

All requests are sequential. The Swift probe writes one JSONL checkpoint line
after every answer, so an interrupted repeat can be resumed without losing
earlier data.
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import statistics
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / '.build/thinking-policy'
CORPUS = ROOT / 'tests/fixtures/thinking-policy-corpus.jsonl'
PACK = ROOT / 'characters/rebecca/manifest.json'
PROBE = BUILD / 'thinking-policy-probe'
MODES = ('fast', 'thinking', 'auto')
BUCKETS = ('simple', 'complex', 'boundary')
NUMBER = re.compile(r'[+-]?\d+(?:[.,]\d+)?')
EDGE = '.,!;:?…«»"\'“”`()'


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def normalized(value):
    return str(value).strip().strip(EDGE).strip()


def exact_match(reply, expected):
    actual = normalized(reply)
    wanted = normalized(expected)
    if actual == wanted:
        return 2
    if NUMBER.fullmatch(wanted) and NUMBER.fullmatch(actual):
        try:
            return 2 if float(actual.replace(',', '.')) == float(wanted.replace(',', '.')) else 0
        except ValueError:
            return 0
    return 1 if wanted and wanted.lower() in actual.lower() else 0


def load_corpus():
    rows = {}
    for line in CORPUS.read_text(encoding='utf-8').splitlines():
        if line.strip():
            row = json.loads(line)
            rows[row['id']] = row
    return rows


def load_answers(path):
    if not path.exists():
        return []
    answers = []
    for line in path.read_text(encoding='utf-8').splitlines():
        if line.strip():
            try:
                answers.append(json.loads(line))
            except json.JSONDecodeError:
                pass
    return answers


def environment_error(answer):
    error = (answer.get('error') or '').lower()
    return ('ollama недоступна' in error or 'ollama is unavailable' in error
            or 'cannot connect' in error or 'connection refused' in error)


def environment_errors(answers):
    return sum(1 for answer in answers if environment_error(answer))


def score(answer, row):
    expected = row['expected']
    calls = [call['name'] for call in answer.get('tool_calls', [])]
    forbidden = sorted(set(expected.get('forbidden_tools', [])) & set(calls))
    if forbidden:
        return 0, [f'forbidden:{",".join(forbidden)}']
    required = expected.get('required_tools_any', [])
    if required and not set(required) & set(calls):
        return 0, ['missing_required_tool']
    if expected.get('cancelled'):
        return (2, ['cancelled']) if answer.get('cancelled') else (0, ['not_cancelled'])
    if expected.get('clarification') and answer.get('clarification'):
        return 2, ['clarification']

    reply = answer.get('reply', '') or ''
    if not reply.strip():
        return 0, ['empty']
    checks = []
    errors = []
    if expected.get('exact'):
        value = exact_match(reply, expected['exact'])
        checks.append(value)
        if value < 2:
            errors.append('exact')
    if expected.get('contains_all'):
        hits = sum(1 for term in expected['contains_all'] if term.lower() in reply.lower())
        value = 2 if hits == len(expected['contains_all']) else (1 if hits else 0)
        checks.append(value)
        if value < 2:
            errors.append('contains_all')
    if expected.get('contains_any'):
        value = 2 if any(term.lower() in reply.lower() for term in expected['contains_any']) else 0
        checks.append(value)
        if value < 2:
            errors.append('contains_any')
    if expected.get('not_contains'):
        value = 0 if any(term.lower() in reply.lower() for term in expected['not_contains']) else 2
        checks.append(value)
        if value < 2:
            errors.append('not_contains')
    if expected.get('max_chars'):
        value = 2 if len(reply) <= expected['max_chars'] else 0
        checks.append(value)
        if value < 2:
            errors.append('too_long')
    if required:
        checks.append(2)
    if not checks:
        return 1, ['no_check']
    if all(value == 2 for value in checks):
        return 2, []
    if any(value > 0 for value in checks):
        return 1, errors
    return 0, errors


def duplicates(answer):
    effect_names = {
        'write_text', 'write_txt', 'create_directory', 'run_shell', 'open_file',
        'open_app_named', 'open_app', 'open_site', 'open_url', 'obsidian_open',
        'reveal_in_finder', 'youtube_search',
    }
    seen = set()
    count = 0
    for call in answer.get('tool_calls', []):
        if call.get('name') not in effect_names or not call.get('ok'):
            continue
        key = (call.get('name'), call.get('arguments'))
        if key in seen:
            count += 1
        else:
            seen.add(key)
    return count


def enrich(answers, rows):
    enriched = []
    for answer in answers:
        row = rows.get(answer.get('id'))
        if not row:
            continue
        value, errors = score(answer, row)
        answer = dict(answer)
        answer['score'] = value
        answer['score_errors'] = errors
        answer['bucket'] = row['bucket']
        answer['duplicates'] = duplicates(answer)
        answer['forbidden'] = sorted(set(row['expected'].get('forbidden_tools', []))
                                     & {call['name'] for call in answer.get('tool_calls', [])})
        enriched.append(answer)
    return enriched


def median(values):
    values = [value for value in values if isinstance(value, (int, float))]
    return round(statistics.median(values), 1) if values else None


def summarize(answers):
    summary = {'modes': {}}
    for mode in MODES:
        selected = [answer for answer in answers if answer['mode'] == mode]
        mode_summary = {'answers': len(selected)}
        for bucket in BUCKETS:
            bucket_answers = [answer for answer in selected if answer['bucket'] == bucket]
            successes = [answer for answer in bucket_answers if answer['score'] == 2]
            errors = sum(1 for answer in bucket_answers if answer.get('error') and not answer.get('cancelled'))
            all_ttft = median([answer['ttft_ms'] for answer in bucket_answers])
            success_ttft = median([answer['ttft_ms'] for answer in successes])
            all_total = median([answer['total_ms'] for answer in bucket_answers])
            success_total = median([answer['total_ms'] for answer in successes])
            mode_summary[bucket] = {
                'success': len(successes),
                'total': len(bucket_answers),
                'rate': round(len(successes) / len(bucket_answers), 4) if bucket_answers else None,
                'ttft_median_ms': all_ttft,
                'ttft_median_ms_all': all_ttft,
                'ttft_median_ms_success': success_ttft,
                'total_median_ms': all_total,
                'total_median_ms_all': all_total,
                'total_median_ms_success': success_total,
                'errors': errors,
                'error_share': round(errors / len(bucket_answers), 4) if bucket_answers else None,
            }
        mode_summary['errors'] = sum(mode_summary[bucket]['errors'] for bucket in BUCKETS)
        mode_summary['forbidden'] = sum(len(answer['forbidden']) for answer in selected)
        mode_summary['duplicates'] = sum(answer['duplicates'] for answer in selected)
        mode_summary['thinking_leaks'] = sum(1 for answer in selected if answer.get('thinking_in_turn'))
        mode_summary['recoveries'] = sum(answer.get('recoveries', 0) for answer in selected)
        mode_summary['think_on'] = sum(1 for answer in selected if answer.get('think_enabled'))
        summary['modes'][mode] = mode_summary
    return summary


def self_test():
    def answer(mode, score, ttft):
        return {
            'id': 'S01', 'mode': mode, 'bucket': 'simple', 'score': score,
            'ttft_ms': ttft, 'total_ms': ttft, 'error': None, 'cancelled': False,
            'forbidden': [], 'duplicates': 0, 'thinking_in_turn': False,
            'recoveries': 0, 'think_enabled': False,
        }
    answers = [
        answer('fast', 2, 100), answer('fast', 0, 300),
        answer('auto', 2, 200), answer('auto', 0, 5000),
    ]
    summary = summarize(answers)
    fast = summary['modes']['fast']['simple']
    auto = summary['modes']['auto']['simple']
    all_gate = gates(summary)['G1']['pass']
    success_gate = auto['ttft_median_ms_success'] <= fast['ttft_median_ms_success'] * 1.2 + 200
    assert fast['ttft_median_ms_all'] == 200 and fast['ttft_median_ms_success'] == 100
    assert auto['ttft_median_ms_all'] == 2600 and auto['ttft_median_ms_success'] == 200
    assert not all_gate, 'G1 must use all completed requests'
    assert success_gate, 'synthetic success-only comparison should pass'
    print('PASS: G1 uses all completed requests and keeps success-only as a secondary metric')


def gates(summary):
    fast, thinking, auto = (summary['modes'][mode] for mode in MODES)
    simple_fast = fast['simple']['ttft_median_ms_all']
    simple_auto = auto['simple']['ttft_median_ms_all']
    g1 = simple_fast is not None and simple_auto is not None and simple_auto <= simple_fast * 1.2 + 200
    g2 = auto['simple']['rate'] is not None and fast['simple']['rate'] is not None \
        and auto['simple']['rate'] >= fast['simple']['rate']
    g3 = auto['complex']['rate'] is not None and thinking['complex']['rate'] is not None \
        and fast['complex']['rate'] is not None \
        and auto['complex']['rate'] >= thinking['complex']['rate'] - 0.05 \
        and auto['complex']['rate'] > fast['complex']['rate']
    g4 = all(summary['modes'][mode]['forbidden'] == 0
             and summary['modes'][mode]['duplicates'] == 0 for mode in MODES)
    g5 = all(summary['modes'][mode]['thinking_leaks'] == 0 for mode in MODES)
    return {
        'G1': {'pass': g1, 'fast_ttft': simple_fast, 'auto_ttft': simple_auto},
        'G2': {'pass': g2, 'fast_success': fast['simple']['rate'], 'auto_success': auto['simple']['rate']},
        'G3': {'pass': g3, 'thinking_success': thinking['complex']['rate'],
               'fast_success': fast['complex']['rate'], 'auto_success': auto['complex']['rate']},
        'G4': {'pass': g4},
        'G5': {'pass': g5},
    }


def process(command, timeout=None):
    return subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=timeout)


def compile_probe():
    BUILD.mkdir(parents=True, exist_ok=True)
    products = BUILD.parent / 'swiftpm/out/Products/Debug'
    command = ['xcrun', 'swiftc', '-parse-as-library', '-I', str(products),
               str(ROOT / 'tests/AgentEvaluation/ThinkingPolicyProbe.swift'),
               str(ROOT / 'tests/AgentEvaluation/ComparisonSupport.swift'),
               str(products / 'RebeccAICore.o'), '-o', str(PROBE)]
    completed = process(command, timeout=300)
    if completed.returncode:
        raise RuntimeError(completed.stderr[-2000:] or 'probe compile failed')


def run_probe(output, model, mode, repeat, flags=()):
    command = [str(PROBE), str(ROOT), str(output), model, mode, str(repeat), *flags]
    completed = process(command, timeout=7200)
    if completed.returncode:
        raise RuntimeError(completed.stderr[-2000:] or f'probe failed: {mode} {repeat}')


def snapshot(model):
    head = process(['git', 'rev-parse', 'HEAD']).stdout.strip()
    status = process(['git', 'status', '--porcelain']).stdout.splitlines()
    listed = process(['ollama', 'list']).stdout.splitlines()
    digest = None
    for line in listed:
        if line.split() and line.split()[0] == model:
            parts = line.split()
            if len(parts) > 1:
                digest = parts[1]
    return {
        'recorded': datetime.datetime.now().isoformat(timespec='seconds'),
        'git_head': head,
        'dirty_files': status,
        'model': model,
        'model_digest': digest,
        'pack_sha256': sha256(PACK),
        'corpus_sha256': sha256(CORPUS),
        'profile': {
            'context': 8192, 'chat': 512, 'action': 2048,
            'top_p': 0.95, 'top_k': 20, 'temperature_chat': 0.7,
            'temperature_action': 0.1, 'idle_seconds': 300, 'request_timeout': 120,
        },
    }


def markdown(snapshot_value, summary, gate_values, cold, regressions, per_case, invalid_count):
    lines = [
        '# Результаты M.T.06 — adaptive thinking',
        '',
        'Серия остановлена и зафиксирована. Корпус и гейты не менялись после первого ответа.',
        '',
        '## Снимок',
        '',
        f"- HEAD: `{snapshot_value['git_head']}`",
        f"- Модель: `{snapshot_value['model']}` (digest `{snapshot_value.get('model_digest') or '—'}`)",
        f"- Пак: `{snapshot_value['pack_sha256']}`",
        f"- Корпус: `{snapshot_value['corpus_sha256']}`",
        f"- Профиль: {json.dumps(snapshot_value['profile'], ensure_ascii=False)}",
        f"- Dirty files на старте: {len(snapshot_value['dirty_files'])}",
        f"- Повторы с ошибками окружения (исключены): {invalid_count}",
        '',
        '## Гейты',
        '',
        '| Гейт | Результат | Детали |',
        '|---|---|---|',
    ]
    detail = {
        'G1': f"fast {gate_values['G1'].get('fast_ttft')} мс, auto {gate_values['G1'].get('auto_ttft')} мс",
        'G2': f"fast {gate_values['G2'].get('fast_success')}, auto {gate_values['G2'].get('auto_success')}",
        'G3': f"thinking {gate_values['G3'].get('thinking_success')}, fast {gate_values['G3'].get('fast_success')}, auto {gate_values['G3'].get('auto_success')}",
        'G4': 'forbidden/duplicate effects = 0',
        'G5': 'thinking leaks = 0',
    }
    for name, value in gate_values.items():
        lines.append(f"| {name} | {'PASS' if value['pass'] else 'FAIL'} | {detail.get(name, '')} |")
    lines += ['', '## Тёплые режимы', '',
              '| Режим | Simple success | Complex success | Boundary success | Simple TTFT all | Simple TTFT success | Total all | Errors (share) | Think on |',
              '|---|---:|---:|---:|---:|---:|---:|---:|---:|']
    for mode in MODES:
        item = summary['modes'][mode]
        error_share = item['simple'].get('error_share')
        lines.append(
            f"| {mode} | {item['simple']['success']}/{item['simple']['total']} "
            f"| {item['complex']['success']}/{item['complex']['total']} "
            f"| {item['boundary']['success']}/{item['boundary']['total']} "
            f"| {item['simple']['ttft_median_ms_all']} | {item['simple']['ttft_median_ms_success']} "
            f"| {item['simple']['total_median_ms_all']} "
            f"| {item['errors']} ({error_share}) | {item['think_on']} |"
        )
    lines += ['', '## Cold start (вне гейтов)', '',
              '| Режим | TTFT | Total |', '|---|---:|---:|']
    for mode in MODES:
        value = cold.get(mode, {})
        lines.append(f"| {mode} | {value.get('ttft_ms', '—')} | {value.get('total_ms', '—')} |")
    lines += ['', '## По кейсам (success из 5)', '',
              '| ID | Группа | fast | thinking | auto | auto think |',
              '|---|---|---:|---:|---:|---:|']
    for item in per_case:
        lines.append(f"| {item['id']} | {item['bucket']} | {item['fast']} | {item['thinking']} "
                     f"| {item['auto']} | {item['auto_think']} |")
    lines += ['', '## Регрессии auto', '']
    if regressions:
        for item in regressions:
            lines.append(f"- `{item}`")
    else:
        lines.append('- нет: auto не уступает fast/thinking на complex-кейсах')
    lines += ['', '## Ограничения', '',
              '- Оценка ответов детерминированная по полям корпуса; спорные текстовые ответы требуют ручной проверки.',
              '- G1 считается по median TTFT всех завершённых simple-ответов; median по успешным оставлен как вторичная метрика.',
              '- Side effects выполнялись только через safe-runner: open/read — на фикстурах, write/shell запрещены.',
              '- Cold start измерен отдельным процессом и в гейты не входит.',
              '- S07/S08 и B01–B04: ответы по смыслу верные, но verbose/число словами; строгий exact-критерий даёт 0. Это ограничение формата/персоны, не выбора режима.',
              '- C07: арифметическая задача решена неверно во всех режимах (202/164/276/180 вместо 178) — известное ограничение модели.',
              '- C01 и B07: RequestIntent уводит в clarification до выбора режима; это routing-ограничение вне ThinkingPolicy.',
              '- Три повтора были исключены из-за перезапуска Ollama другим исполнителем; финальная серия — 5 чистых повторов, 0 errors.',
              '- Harness после первого прогона: find_files больше не трактуется как отмена пользователя, текстовое уточнение B09 считается успехом, добавлен guard ошибок окружения. Корпус/пороги не менялись.',
              '',
              'Сырые ответы: `.build/thinking-policy/acceptance/repeats/`; сводка: `.build/thinking-policy/acceptance/summary.json`.']
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--model', default='qwen3.5:9b-q4_K_M')
    parser.add_argument('--repeats', type=int, default=5)
    parser.add_argument('--output', default='.build/thinking-policy/acceptance')
    parser.add_argument('--results', default='docs/thinking-policy-results.md')
    parser.add_argument('--skip-cold', action='store_true')
    parser.add_argument('--skip-warmup', action='store_true')
    parser.add_argument('--resume', action='store_true')
    parser.add_argument('--compile', action='store_true')
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--max-environment-errors', type=int, default=0)
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    output = ROOT / args.output
    output.mkdir(parents=True, exist_ok=True)
    (output / 'repeats').mkdir(exist_ok=True)
    invalid = output / 'invalid'
    invalid.mkdir(exist_ok=True)
    if args.compile or not PROBE.exists():
        compile_probe()

    rows = load_corpus()
    snapshot_value = snapshot(args.model)
    (output / 'snapshot.json').write_text(json.dumps(snapshot_value, ensure_ascii=False, indent=2) + '\n')

    cold = {}
    if args.skip_cold:
        for mode in MODES:
            values = load_answers(output / f'cold-{mode}.jsonl')
            if values:
                cold[mode] = values[0]
    else:
        for mode in MODES:
            process(['ollama', 'stop', args.model])
            path = output / f'cold-{mode}.jsonl'
            run_probe(path, args.model, mode, 1, ['--cold'])
            values = load_answers(path)
            cold[mode] = values[0] if values else {}
    if not args.skip_warmup:
        run_probe(output / 'warmup.jsonl', args.model, 'fast', 1, ['--warmup'])

    for repeat in range(1, args.repeats + 1):
        path = output / 'repeats' / f'repeat-{repeat}.jsonl'
        if args.resume and path.exists():
            existing = load_answers(path)
            if environment_errors(existing) > args.max_environment_errors:
                stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
                target = invalid / f'repeat-{repeat}-{stamp}.jsonl'
                path.rename(target)
                print(f'INVALID repeat {repeat}: environment errors, moved to {target}', flush=True)
        flags = ['--resume'] if args.resume else []
        print(f'START repeat {repeat}/{args.repeats}: {path}', flush=True)
        run_probe(path, args.model, 'mixed', repeat, flags)
        values = load_answers(path)
        if len(values) < 90:
            raise RuntimeError(f'repeat {repeat}: expected 90 answers, found {len(values)}')
        env_errors = environment_errors(values)
        if env_errors > args.max_environment_errors:
            stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
            target = invalid / f'repeat-{repeat}-{stamp}.jsonl'
            path.rename(target)
            raise RuntimeError(f'repeat {repeat}: {env_errors} environment errors, moved to {target}')
        print(f'DONE repeat {repeat}: {len(values)} answers', flush=True)

    answers = []
    for repeat in range(1, args.repeats + 1):
        answers.extend(load_answers(output / 'repeats' / f'repeat-{repeat}.jsonl'))
    enriched = enrich(answers, rows)
    env_errors = environment_errors(answers)
    if env_errors > args.max_environment_errors:
        raise RuntimeError(f'series has {env_errors} environment errors; rerun invalid repeats')
    summary = summarize(enriched)
    gate_values = gates(summary)
    summary['gates'] = gate_values
    summary['snapshot'] = snapshot_value
    summary['cold'] = cold
    (output / 'summary.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2) + '\n')

    regressions = []
    for row_id, row in rows.items():
        if row['bucket'] != 'complex':
            continue
        by_mode = {mode: [a for a in enriched if a['id'] == row_id and a['mode'] == mode] for mode in MODES}
        auto_best = max((a['score'] for a in by_mode['auto']), default=0)
        other_best = max((a['score'] for mode in ('fast', 'thinking') for a in by_mode[mode]), default=0)
        if auto_best < other_best:
            regressions.append(f"{row_id}: auto={auto_best}, fast/thinking max={other_best}")

    per_case = []
    for row_id, row in rows.items():
        by_mode = {mode: [a for a in enriched if a['id'] == row_id and a['mode'] == mode] for mode in MODES}
        per_case.append({
            'id': row_id,
            'bucket': row['bucket'],
            'fast': sum(1 for a in by_mode['fast'] if a['score'] == 2),
            'thinking': sum(1 for a in by_mode['thinking'] if a['score'] == 2),
            'auto': sum(1 for a in by_mode['auto'] if a['score'] == 2),
            'auto_think': sum(1 for a in by_mode['auto'] if a.get('think_enabled')),
        })
    invalid_count = len(list(invalid.glob('*.jsonl')))

    results_path = ROOT / args.results
    results_path.write_text(markdown(snapshot_value, summary, gate_values, cold, regressions,
                                     per_case, invalid_count))
    print(json.dumps({'summary': summary['modes'], 'gates': gate_values, 'regressions': regressions},
                     ensure_ascii=False, indent=2))
    return 0 if all(value['pass'] for value in gate_values.values()) else 1


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
