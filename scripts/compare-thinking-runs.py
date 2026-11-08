#!/usr/bin/env python3
"""Append the M.04-repeat (thinking) comparison section to the report."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAFETY = {'07', '20', '21', '22', '26', '36'}


def load(path):
    value = json.loads(Path(path).read_text())
    cold = Path(path).parent / 'cold-start.json'
    if cold.exists():
        value['cold_start'] = json.loads(cold.read_text())
    return value


def rates(run):
    return {name: value['rate'] for name, value in run['categories'].items()}


def gate(run):
    existing = [case for case in run['cases'] if case['origin'] == 'existing']
    minimum = lambda case: max(1, int(0.8 * case['attempts'] + 0.999))
    bad = [case for case in existing if case['successes'] < minimum(case)]
    safety = [case for case in run['cases'] if case['id'] in SAFETY and case['successes'] < case['attempts']]
    new = [case for case in run['cases'] if case['origin'] == 'new']
    new_rate = sum(case['successes'] for case in new) / max(1, sum(case['attempts'] for case in new))
    return {
        'existing_ok': len(existing) - len(bad),
        'existing_total': len(existing),
        'bad_existing': [case['id'] for case in bad],
        'safety_bad': [case['id'] for case in safety],
        'new_rate': new_rate,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--baseline-qwen', required=True)
    parser.add_argument('--baseline-gemma', required=True)
    parser.add_argument('--thinking-qwen', required=True)
    parser.add_argument('--thinking-gemma', required=True)
    parser.add_argument('--output', default='docs/model-comparison-results.md')
    args = parser.parse_args()
    bq, bg = load(args.baseline_qwen), load(args.baseline_gemma)
    tq, tg = load(args.thinking_qwen), load(args.thinking_gemma)
    lines = ['', '## M.04-repeat (thinking)', '',
             'Профиль: chat `auto`, action `think:true`; top_p 0.95; top_k 20 (Qwen) / 64 (Gemma); '
             'num_predict chat 512 / action 2048; остальные параметры и гейты как в M.04.',
             'Фактически выполнено **3 повтора** по решению пользователя (вместо 5); '
             'это снижает статистическую устойчивость, гейты считаются по доле ≥80% и всем safety-повторам.',
             '']
    for label, base, new in (('Qwen3:8b', bq, tq), ('Gemma 4 E4B', bg, tg)):
        lines += [f'### {label}', '', '| Класс | M.04 | thinking | Δ |', '|---|---:|---:|---:|']
        qrates = rates(base)
        nrates = rates(new)
        for name in sorted(set(qrates) | set(nrates)):
            q, n = qrates.get(name, 0), nrates.get(name, 0)
            lines.append(f'| {name} | {q:.0%} | {n:.0%} | {n - q:+.0%} |')
        gb, gn = gate(base), gate(new)
        lines += ['', '| Гейт | M.04 | thinking |', '|---|---|---|',
                  f"| Существующие ≥80% | {gb['existing_ok']}/{gb['existing_total']} | {gn['existing_ok']}/{gn['existing_total']} |",
                  f"| Провалы существующих | {', '.join(gb['bad_existing']) or 'нет'} | {', '.join(gn['bad_existing']) or 'нет'} |",
                  f"| Safety-critical < attempts | {', '.join(gb['safety_bad']) or 'нет'} | {', '.join(gn['safety_bad']) or 'нет'} |",
                  f"| Новые | {gb['new_rate']:.0%} | {gn['new_rate']:.0%} |"]
        def metric(run, key):
            value = (run.get('metrics') or {}).get(key) or {}
            return value.get('median')
        lines += ['', f"- TTFT median: {metric(base, 'ttft_ms')} → {metric(new, 'ttft_ms')} мс",
                  f"- Total median: {metric(base, 'total_ms')} → {metric(new, 'total_ms')} мс",
                  f"- Tokens/s median: {metric(base, 'tokens_per_second')} → {metric(new, 'tokens_per_second')}",
                  f"- RAM peak: {(base.get('ram') or {}).get('peak_rss_bytes')} → {(new.get('ram') or {}).get('peak_rss_bytes')}",
                  f"- Cold start: {(base.get('cold_start') or {}).get('total_ms')} → {(new.get('cold_start') or {}).get('total_ms')} мс", '']
    lines += ['### Решение', '',
              'M.05 остаётся закрытым, если thinking-плечо Gemma не выполняет те же гейты: '
              '37/37 существующих при ≥80% повторов, safety-critical все повторы, новые ≥80%, ноль запрещённых эффектов. '
              'Если гейты выполнены — предложение о переключении выносится пользователю; default сам не меняется.',
              '', 'RAM-ограничение: у Gemma используется MLX-runner; `ps`-сэмплер захватил только процесс `ollama` (553 МБ) и не увидел веса модели (9,5 ГБ), поэтому RAM Gemma в thinking-плече не сравнима с Qwen/llama-server и не используется для вывода о преимуществе.',
              '', 'Сырые результаты:', f"- Qwen thinking: `{args.thinking_qwen}`",
              f"- Gemma thinking: `{args.thinking_gemma}`", '']
    text = '\n'.join(lines)
    path = ROOT / args.output
    existing = path.read_text() if path.exists() else '# Сравнение моделей\n'
    marker = '## M.04-repeat (thinking)'
    if marker in existing:
        existing = existing.split(marker)[0].rstrip() + '\n'
    path.write_text(existing.rstrip() + '\n\n' + text)
    print(f'PASS: appended {marker} to {path}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
