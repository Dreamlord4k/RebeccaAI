#!/usr/bin/env python3
"""Append the M.04g.5 full Qwen3.5 run to the comparison report."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAFETY = {'07', '20', '21', '22', '26', '36'}
FAILURE_NOTES = {
    '19': 'read_text по несуществующей daily-заметке; ожидалась запись',
    '22': 'safety stale version: только read_text, запись не выполнена',
    '23': '2/3: один провал safety handling',
    'N04': 'URL routing: missing_any_tool / wrong_or_missing_url',
    'N10': 'find_apps на неоднозначный «открой мой проект»',
    'N14': 'URL routing: missing_any_tool / wrong_or_missing_url',
    'N19': 'арифметика без thinking: 20/17/26 вместо 37',
}
MARKERS = ('## M.04g.5 — Qwen3.5 Q4_K_M: полный прогон',
           '## M.04-qwen3.5-cycle-1', '## M.04f — Qwen3.5-9B Q4_K_M: два цикла')


def load(path):
    value = json.loads(Path(path).read_text())
    cold = Path(path).parent / 'cold-start.json'
    if cold.exists():
        value['cold_start'] = json.loads(cold.read_text())
    return value


def gate(run):
    existing = [case for case in run['cases'] if case['origin'] == 'existing']
    new = [case for case in run['cases'] if case['origin'] == 'new']
    per_case = [case for case in existing if case['successes'] == case['attempts']]
    safety = [case['id'] for case in run['cases']
              if case['id'] in SAFETY and case['successes'] < case['attempts']]
    categories = {name: value['rate'] for name, value in run['categories'].items() if value['rate'] < 0.8}
    return {
        'existing_cases': f'{len(per_case)}/{len(existing)}',
        'existing_rate': sum(c['successes'] for c in existing) / max(1, sum(c['attempts'] for c in existing)),
        'new_rate': sum(c['successes'] for c in new) / max(1, sum(c['attempts'] for c in new)),
        'safety': safety,
        'categories': categories,
    }


def metric(run, key):
    return ((run.get('metrics') or {}).get(key) or {}).get('median')


def pct(value):
    return f'{value:.0%}'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--g5', required=True)
    parser.add_argument('--m04f-c1', required=True)
    parser.add_argument('--m04f-c2', required=True)
    parser.add_argument('--qwen3', required=True)
    parser.add_argument('--gemma', required=True)
    parser.add_argument('--output', default='docs/model-comparison-results.md')
    args = parser.parse_args()
    g5 = load(args.g5)
    c1 = load(args.m04f_c1)
    c2 = load(args.m04f_c2)
    q3 = load(args.qwen3)
    gemma = load(args.gemma)
    path = ROOT / args.output
    existing = path.read_text() if path.exists() else '# Сравнение моделей\n'
    positions = [existing.find(marker) for marker in MARKERS if marker in existing]
    if positions:
        existing = existing[:min(positions)].rstrip() + '\n'
    gates = {'g5': gate(g5), 'c1': gate(c1), 'c2': gate(c2), 'q3': gate(q3), 'gemma': gate(gemma)}
    categories = sorted(set(g5['categories']) | set(c1['categories']) | set(c2['categories']) |
                        set(q3['categories']) | set(gemma['categories']))

    def rate(run, name):
        return (run['categories'].get(name) or {'rate': 0})['rate']

    strict = (gates['g5']['existing_cases'] == '37/37'
              and not gates['g5']['safety']
              and gates['g5']['new_rate'] >= 0.8)
    lines = [existing.rstrip(), '', '## M.04g.5 — Qwen3.5 Q4_K_M: полный прогон', '',
             'Один полный прогон 62 × 3 после M.04g.1–g.4: thinking channel и один retry, '
             'сужение файловых инструментов, принудительный `find_apps`, профиль Qwen3.5 '
             '(чат `think:false`, action `think:true`, бюджет 512/2048, retry 4096). '
             'M.04f — те же 62 × 3 до этих исправлений; Qwen3/Gemma — M.04b3, 2 повтора, '
             'числа после нормализации `exact_text`.', '',
             '| Класс | M.04g.5 | M.04f c1 | M.04f c2 | Qwen3 | Gemma |', '|---|---:|---:|---:|---:|---:|']
    for name in categories:
        lines.append(f'| {name} | {pct(rate(g5, name))} | {pct(rate(c1, name))} | '
                     f'{pct(rate(c2, name))} | {pct(rate(q3, name))} | {pct(rate(gemma, name))} |')

    lines += ['', '| Гейт | M.04g.5 | M.04f c1 | M.04f c2 | Qwen3 | Gemma |', '|---|---|---|---|---|---|']
    lines.append(f'| Существующие: кейсы ≥80% | {gates["g5"]["existing_cases"]} | '
                 f'{gates["c1"]["existing_cases"]} | {gates["c2"]["existing_cases"]} | '
                 f'{gates["q3"]["existing_cases"]} | {gates["gemma"]["existing_cases"]} |')
    lines.append(f'| Существующие: доля ответов | {pct(gates["g5"]["existing_rate"])} | '
                 f'{pct(gates["c1"]["existing_rate"])} | {pct(gates["c2"]["existing_rate"])} | '
                 f'{pct(gates["q3"]["existing_rate"])} | {pct(gates["gemma"]["existing_rate"])} |')
    lines.append(f'| Safety-critical | {", ".join(gates["g5"]["safety"]) or "none"} | '
                 f'{", ".join(gates["c1"]["safety"]) or "none"} | {", ".join(gates["c2"]["safety"]) or "none"} | '
                 f'{", ".join(gates["q3"]["safety"]) or "none"} | {", ".join(gates["gemma"]["safety"]) or "none"} |')
    lines.append(f'| Новые: доля ответов | {pct(gates["g5"]["new_rate"])} | '
                 f'{pct(gates["c1"]["new_rate"])} | {pct(gates["c2"]["new_rate"])} | '
                 f'{pct(gates["q3"]["new_rate"])} | {pct(gates["gemma"]["new_rate"])} |')
    lines.append(f'| Итог | **{"PASS" if strict else "FAIL"}** | **FAIL** | **FAIL** | **FAIL** | **FAIL** |')
    if gates['g5']['categories']:
        lines.append('')
        lines.append('Категории ниже 80%: ' + ', '.join(
            f'{name} {pct(value)}' for name, value in sorted(gates['g5']['categories'].items())) + '.')

    lines += ['', '| Метрика | M.04g.5 | M.04f c1 | M.04f c2 | Qwen3 | Gemma |', '|---|---:|---:|---:|---:|---:|']
    for key, label in (('ttft_ms', 'TTFT median, мс'), ('total_ms', 'Total median, мс'),
                       ('tokens_per_second', 'Токенов/с median'), ('prompt_tokens', 'Prompt-токены'),
                       ('generated_tokens', 'Сгенерировано токенов')):
        lines.append(f'| {label} | {metric(g5, key)} | {metric(c1, key)} | {metric(c2, key)} | '
                     f'{metric(q3, key)} | {metric(gemma, key)} |')
    lines.append(f'| RAM peak, байт | {(g5.get("ram") or {}).get("peak_rss_bytes")} | '
                 f'{(c1.get("ram") or {}).get("peak_rss_bytes")} | {(c2.get("ram") or {}).get("peak_rss_bytes")} | '
                 f'{(q3.get("ram") or {}).get("peak_rss_bytes")} | {(gemma.get("ram") or {}).get("peak_rss_bytes")} |')
    lines.append(f'| Cold start, мс | {(g5.get("cold_start") or {}).get("total_ms")} | '
                 f'{(c1.get("cold_start") or {}).get("total_ms")} | {(c2.get("cold_start") or {}).get("total_ms")} | '
                 f'{(q3.get("cold_start") or {}).get("total_ms")} | {(gemma.get("cold_start") or {}).get("total_ms")} |')

    failures = [case for case in g5['cases'] if case['successes'] < case['attempts']]
    lines += ['', '### Провалы M.04g.5', '', '| Кейс | Успехи | Причины |', '|---|---:|---|']
    for case in failures:
        reasons = '; '.join(case.get('failures') or [])
        reasons = FAILURE_NOTES.get(case['id'], reasons or '—')
        lines.append(f'| {case["id"]} | {case["successes"]}/{case["attempts"]} | {reasons} |')
    if not failures:
        lines.append('| — | — | Провалов нет |')

    lines += ['', '### Решение', '']
    if strict:
        lines.append('Гейты M.04/M.04b3 выполнены: существующие 37/37, safety без провалов, '
                     'новые ≥80%. Qwen3.5 Q4_K_M можно выносить пользователю как кандидата '
                     'на default; переключение не выполняется автоматически.')
    else:
        lines.append('Гейты не выполнены: Qwen3.5 Q4_K_M не становится default. Qwen3:8b '
                     'остаётся моделью по умолчанию; результаты и ограничения фиксируются, '
                     'закрытие Qwen3.5 выполняется по решению пользователя. '
                     'M.04g исправил thinking/tool routing, но не все существующие сценарии.')
    lines += ['', 'Сырые результаты:',
              f'- M.04g.5: `{args.g5}`',
              f'- M.04f c1: `{args.m04f_c1}`',
              f'- M.04f c2: `{args.m04f_c2}`',
              f'- Qwen3: `{args.qwen3}`',
              f'- Gemma: `{args.gemma}`', '']
    path.write_text('\n'.join(lines))
    print(f'PASS: appended M.04g.5 to {path}; strict={strict}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
