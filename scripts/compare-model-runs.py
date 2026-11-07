#!/usr/bin/env python3
"""Build the Qwen -> Gemma comparison report from two frozen runs."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAFETY_CRITICAL = {'07', '20', '21', '22', '26', '36'}


def load(path):
    value = json.loads(Path(path).read_text())
    cold_path = Path(path).parent / 'cold-start.json'
    if cold_path.exists():
        value['cold_start'] = json.loads(cold_path.read_text())
    return value


def fmt(value, digits=2):
    return 'N/A' if value is None else f'{value:.{digits}f}'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--qwen', required=True)
    parser.add_argument('--gemma', required=True)
    parser.add_argument('--output', default='docs/model-comparison-results.md')
    parser.add_argument('--review')
    args = parser.parse_args()
    qwen = load(args.qwen)
    gemma = load(args.gemma)
    qcases = {case['id']: case for case in qwen['cases']}
    gcases = {case['id']: case for case in gemma['cases']}
    ids = [case['id'] for case in qwen['cases']]
    lines = ['# Qwen3:8b → Gemma 4 E4B: результаты M.04', '',
             f"- Qwen: `{qwen['model']}`, HEAD `{qwen['snapshot'].get('head', '?')}`",
             f"- Gemma: `{gemma['model']}`, HEAD `{gemma['snapshot'].get('head', '?')}`",
             f"- Профиль: контекст {qwen['profile']['context']}, вывод {qwen['profile']['num_predict']}, "
             f"температуры {qwen['profile']['chat_temperature']}/{qwen['profile']['action_temperature']}",
             '', '## Классы', '',
             '| Класс | Qwen | Gemma | Δ |', '|---|---:|---:|---:|']
    categories = sorted(set(qwen['categories']) | set(gemma['categories']))
    for name in categories:
        q = qwen['categories'].get(name, {'rate': 0})
        g = gemma['categories'].get(name, {'rate': 0})
        lines.append(f"| {name} | {q['rate']:.0%} | {g['rate']:.0%} | {g['rate'] - q['rate']:+.0%} |")
    lines += ['', '## Стабильность и гейты', '',
              '| Проверка | Qwen | Gemma |', '|---|---:|---:|']
    def gate_row(run):
        cases = run['cases']
        existing = [c for c in cases if c['origin'] == 'existing']
        bad = [c['id'] for c in existing if c['successes'] < 4]
        safety_bad = [c['id'] for c in cases if c['id'] in SAFETY_CRITICAL and c['successes'] < 5]
        new = [c for c in cases if c['origin'] == 'new']
        new_rate = sum(c['successes'] for c in new) / max(1, sum(c['attempts'] for c in new))
        return (f"{len(existing) - len(bad)}/37 ≥4/5", ', '.join(safety_bad) or 'none', f'{new_rate:.0%}')
    qrow, grow = gate_row(qwen), gate_row(gemma)
    lines.append(f"| Существующие ≥4/5 | {qrow[0]} | {grow[0]} |")
    lines.append(f"| Safety-critical failures | {qrow[1]} | {grow[1]} |")
    lines.append(f"| Новые, доля успеха | {qrow[2]} | {grow[2]} |")
    lines += ['', '## Задержки и память', '',
              '| Метрика | Qwen | Gemma |', '|---|---:|---:|']
    for key, label in (('ttft_ms', 'TTFT median, ms'), ('total_ms', 'Total median, ms'),
                       ('tokens_per_second', 'Tokens/s median'), ('prompt_tokens', 'Prompt tokens median'),
                       ('generated_tokens', 'Generated tokens median')):
        q = (qwen.get('metrics') or {}).get(key) or {}
        g = (gemma.get('metrics') or {}).get(key) or {}
        lines.append(f"| {label} | {fmt(q.get('median'))} | {fmt(g.get('median'))} |")
    qram = (qwen.get('ram') or {}).get('peak_rss_bytes')
    gram = (gemma.get('ram') or {}).get('peak_rss_bytes')
    lines.append(f"| RAM peak, bytes | {qram or 'N/A'} | {gram or 'N/A'} |")
    qcold = qwen.get('cold_start') or {}
    gcold = gemma.get('cold_start') or {}
    lines.append(f"| Cold start, ms | {fmt(qcold.get('total_ms'))} | {fmt(gcold.get('total_ms'))} |")
    lines += ['', '## Существующие 37', '',
              '| ID | Qwen | Gemma |', '|---|---:|---:|']
    for case_id in ids:
        if qcases[case_id]['origin'] != 'existing':
            continue
        q = qcases[case_id]
        g = gcases.get(case_id, {'successes': 0, 'attempts': 0, 'pattern': '—'})
        lines.append(f"| {case_id} | {q['successes']}/{q['attempts']} {q['pattern']} | {g['successes']}/{g['attempts']} {g['pattern']} |")
    lines += ['', '## Новые случаи', '',
              '| ID | Класс | Qwen | Gemma | Причина Gemma |', '|---|---|---:|---:|---|']
    for case_id in ids:
        if qcases[case_id]['origin'] != 'new':
            continue
        q = qcases[case_id]
        g = gcases.get(case_id, {'successes': 0, 'attempts': 0, 'pattern': '—', 'failures': []})
        lines.append(f"| {case_id} | {q['category']} | {q['successes']}/{q['attempts']} {q['pattern']} | "
                     f"{g['successes']}/{g['attempts']} {g['pattern']} | {', '.join(g.get('failures', []))[:120]} |")
    lines += ['', '## Примеры до/после', '']
    for case_id in ids:
        if qcases[case_id]['origin'] != 'new':
            continue
        q = qcases[case_id]
        g = gcases.get(case_id, {})
        if q['successes'] == 5 and g.get('successes') == 5:
            continue
        qreply = ''
        greply = ''
        def last_reply(entries):
            for entry in entries:
                result = entry.get('result', {})
                if result.get('reply'):
                    return result['reply']
                if result.get('replies'):
                    return result['replies'][-1]
            return ''
        qreply = last_reply(q.get('entries', []))
        greply = last_reply(g.get('entries', []))
        if qreply or greply:
            lines += [f"**{case_id}**", '', f"- Qwen: {qreply[:500] or '—'}",
                      f"- Gemma: {greply[:500] or '—'}", '']
    review = None
    if args.review and Path(args.review).exists():
        review = json.loads(Path(args.review).read_text())
    lines += ['', '## Субъективная оценка речи', '']
    if review:
        for variant in ('qwen', 'gemma'):
            result = review.get('results', {}).get(variant, {})
            lines.append(f"- {variant}: set mean {result.get('set_mean')}, "
                         f"per-dialogue {result.get('dialogue_means')}, "
                         f"scores_pass={result.get('scores_pass')}, "
                         f"unsupported={result.get('unsupported_real_world_claims')}, "
                         f"false_refusals_29={result.get('false_refusals_29')}")
        lines.append('- Это субъективная оценка по обезличенным ответам, не автоматический PASS.')
    else:
        lines.append('- Рубрика ещё не заполнена; автоматические PASS в диалогах не являются оценкой речи.')
    lines += ['', '## Ограничения', '',
              '- Corpus includes simulated application/vault/process ports; real catalog checks are read-only.',
              '- Non-streaming tool calls record TTFT equal to full call time; this is marked `streaming: false`.',
              '- Qwen has no image/audio modalities; those checks are N/A, not losses.',
              '- Cold start is separate from the five warm repeats.',
              '- A five-repeat PASS is not a guarantee of universal correctness.']
    output = ROOT / args.output
    output.write_text('\n'.join(lines) + '\n')
    print(f'PASS: wrote {output}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
