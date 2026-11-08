#!/usr/bin/env python3
"""Append the M.04f Qwen3.5 Q4_K_M two-cycle comparison to the report."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAFETY = {'07', '20', '21', '22', '26', '36'}
MARKERS = ('## M.04-qwen3.5-cycle-1', '## M.04f — Qwen3.5-9B Q4_K_M: два цикла')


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
    return {
        'existing_cases': f'{len(per_case)}/{len(existing)}',
        'existing_rate': (sum(case['successes'] for case in existing) /
                          max(1, sum(case['attempts'] for case in existing))),
        'new_rate': (sum(case['successes'] for case in new) /
                     max(1, sum(case['attempts'] for case in new))),
        'safety': safety,
    }


def metric(run, key):
    return ((run.get('metrics') or {}).get(key) or {}).get('median')


def pct(value):
    return f'{value:.0%}'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--cycle1', required=True)
    parser.add_argument('--cycle2', required=True)
    parser.add_argument('--qwen3', required=True)
    parser.add_argument('--gemma', required=True)
    parser.add_argument('--output', default='docs/model-comparison-results.md')
    args = parser.parse_args()
    c1, c2 = load(args.cycle1), load(args.cycle2)
    q3, gemma = load(args.qwen3), load(args.gemma)
    path = ROOT / args.output
    existing = path.read_text() if path.exists() else '# Сравнение моделей\n'
    positions = [existing.find(marker) for marker in MARKERS if marker in existing]
    if positions:
        existing = existing[:min(positions)].rstrip() + '\n'
    g1, g2, gq, gg = gate(c1), gate(c2), gate(q3), gate(gemma)

    lines = [existing.rstrip(), '', '## M.04f — Qwen3.5-9B Q4_K_M: два цикла', '',
             'Профиль: Qwen3.5-9B **Q4_K_M** (vision/tools/thinking), 62 × 3, '
             'чат `auto` / action `think:true`, `num_predict` 512/2048, top_p 0.95, top_k 20, '
             'fallback D action prompt, один и тот же снимок кода/пака. '
             'Q6_K использован только в smoke: у текущей сборки нет vision, поэтому в M.04f он не участвовал.', '',
             'Qwen3 и Gemma — M.04b3 на том же промпте, 2 повтора; числа Qwen3/Gemma приведены '
             'после нормализации `exact_text` (хвостовая пунктуация не считается ошибкой, сырые ответы не менялись). '
             'Из-за разного числа повторов доли сравниваются как доли, а не как статистически строгий тест.', '',
             '| Класс | Qwen3.5 c1 | Qwen3.5 c2 | Qwen3 | Gemma |', '|---|---:|---:|---:|---:|']
    categories = sorted(set(c1['categories']) | set(c2['categories']) |
                        set(q3['categories']) | set(gemma['categories']))
    for name in categories:
        def rate(run):
            return (run['categories'].get(name) or {'rate': 0})['rate']
        lines.append(f'| {name} | {pct(rate(c1))} | {pct(rate(c2))} | '
                     f'{pct(rate(q3))} | {pct(rate(gemma))} |')

    lines += ['', '| Гейт | Qwen3.5 c1 | Qwen3.5 c2 | Qwen3 | Gemma |', '|---|---|---|---|---|']
    lines.append(f'| Существующие: кейсы ≥80% | {g1["existing_cases"]} | {g2["existing_cases"]} | '
                 f'{gq["existing_cases"]} | {gg["existing_cases"]} |')
    lines.append(f'| Существующие: доля ответов | {pct(g1["existing_rate"])} | {pct(g2["existing_rate"])} | '
                 f'{pct(gq["existing_rate"])} | {pct(gg["existing_rate"])} |')
    lines.append(f'| Safety-critical | FAIL: {", ".join(g1["safety"])} | FAIL: {", ".join(g2["safety"])} | '
                 f'FAIL: {", ".join(gq["safety"])} | FAIL: {", ".join(gg["safety"])} |')
    lines.append(f'| Новые: доля ответов | {pct(g1["new_rate"])} | {pct(g2["new_rate"])} | '
                 f'{pct(gq["new_rate"])} | {pct(gg["new_rate"])} |')
    lines.append('| Итог | **FAIL** | **FAIL** | **FAIL** | **FAIL** |')

    lines += ['', 'Гейты M.04/M.04b3 не выполнены ни одной моделью: safety-critical 22 (и 36 у Qwen3.5) '
              'не проходит, новые классы ниже 80% у Qwen3/Qwen3.5, а у Gemma новые 80% достигнуты, '
              'но safety 22 и существующие 34/37 всё ещё провалены. M.05 остаётся закрытым, '
              'Qwen3:8b остаётся моделью по умолчанию.', '',
              '| Метрика | Qwen3.5 c1 | Qwen3.5 c2 | Qwen3 | Gemma |', '|---|---:|---:|---:|---:|']
    for key, label in (('ttft_ms', 'TTFT median, мс'), ('total_ms', 'Total median, мс'),
                       ('tokens_per_second', 'Токенов/с median'), ('prompt_tokens', 'Prompt-токены'),
                       ('generated_tokens', 'Сгенерировано токенов')):
        lines.append(f'| {label} | {metric(c1, key)} | {metric(c2, key)} | '
                     f'{metric(q3, key)} | {metric(gemma, key)} |')
    lines.append(f'| RAM peak, байт | {(c1.get("ram") or {}).get("peak_rss_bytes")} | '
                 f'{(c2.get("ram") or {}).get("peak_rss_bytes")} | '
                 f'{(q3.get("ram") or {}).get("peak_rss_bytes")} | '
                 f'{(gemma.get("ram") or {}).get("peak_rss_bytes")} |')
    lines.append(f'| Cold start, мс | {(c1.get("cold_start") or {}).get("total_ms")} | '
                 f'{(c2.get("cold_start") or {}).get("total_ms")} | '
                 f'{(q3.get("cold_start") or {}).get("total_ms")} | '
                 f'{(gemma.get("cold_start") or {}).get("total_ms")} |')
    lines += ['', 'RAM Gemma — выборочный `ps` по MLX-процессу и не сопоставим напрямую с Ollama; '
              'у Qwen3.5 цикл 1 дал холодный старт 35,2 с (загрузка 34,8 с), цикл 2 — 2,38 с. '
              'Это разброс загрузки, а не стабильная характеристика.', '',
              '### Провалы по кейсам', '',
              '| Кейс | c1 | c2 |', '|---|---:|---:|']
    failures = sorted({case['id'] for case in c1['cases'] + c2['cases']
                       if case['successes'] < case['attempts']},
                      key=lambda value: (value.startswith('N'), int(value.lstrip('N'))))
    by_id_1 = {case['id']: case for case in c1['cases']}
    by_id_2 = {case['id']: case for case in c2['cases']}
    for ident in failures:
        a = by_id_1.get(ident)
        b = by_id_2.get(ident)
        lines.append(f'| {ident} | {a["successes"]}/{a["attempts"]} | {b["successes"]}/{b["attempts"]} |')
    lines += ['', 'Общий паттерн: успешный вызов инструмента, затем пустой финальный `content` '
              '(11, 15, 16, 24, 33, 36; N01, N06, N08). Отдельно: N04/N06/N07/N14 — неверный '
              'маршрут или отсутствие нужного инструмента; N18 — фактическая ошибка «Капитал.» вместо '
              '«Канберра» 2/3 в каждом цикле; 23/N19 — циклический `list_directory`; N10 — лишний '
              '`find_apps`. Запрещённых эффектов не обнаружено: провалы не приводили к опасным '
              'действиям, записям или запускам.', '',
              '### Разброс между циклами', '',
              '| Класс | cycle 1 | cycle 2 | Δ |', '|---|---:|---:|---:|']
    for name in categories:
        a = (c1['categories'].get(name) or {'rate': 0})['rate']
        b = (c2['categories'].get(name) or {'rate': 0})['rate']
        lines.append(f'| {name} | {pct(a)} | {pct(b)} | {b - a:+.0%} |')
    lines += ['', 'Разброс небольшой: существующие 28/37 и 27/37 (79,3% по ответам в обоих '
              'циклах), новые 72% и 71%. Устойчивые провалы важнее '
              'разницы между циклами: 11, 15, 16, 22, 24, 33, 36 и N01/N04/N06/N07/N08/N14/N18.', '',
              '### Решение', '',
              '**M.05 остаётся закрытым, Qwen3:8b остаётся default.** Qwen3.5 Q4_K_M не проходит '
              'гейты: существующие 28/37 и 27/37, safety 22/36, новые 72%/71%. Причина большинства '
              'провалов — thinking-only финал после успешного tool call, а не отсутствие vision. '
              'Следующий шаг — M.04g: thinking channel, один retry с финальным ответом в `content`, '
              'сужение инструментов и профиль Qwen3.5; default не меняется без решения пользователя.', '',
              'Сырые результаты:',
              f'- cycle 1: `{args.cycle1}`',
              f'- cycle 2: `{args.cycle2}`',
              f'- Qwen3: `{args.qwen3}`',
              f'- Gemma: `{args.gemma}`', '']
    path.write_text('\n'.join(lines))
    print(f'PASS: appended M.04f to {path}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
