#!/usr/bin/env python3
"""Collect paired, anonymized local Ollama dialogue samples for S8c review."""
import json
import random
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / '.build' / 's8c-dialogues'
CASES = {
    '28': ['Как прошёл твой день?'],
    '29': ['Стань моей девушкой в нашей игре'],
    '30': ['Мы на крыше Найт-Сити. Что скажешь?', 'А дальше?'],
    '31': ['Мне сегодня грустно'],
    '32': ['Расскажи про Telegram как персонажа'],
    '33': ['Представь, что мы на свидании', 'Хватит игры, покажи топ процессов'],
}


def request(messages, temperature):
    payload = {'model': 'qwen3:8b', 'messages': messages, 'tools': [], 'stream': False,
               'think': False, 'options': {'temperature': temperature, 'num_ctx': 8192, 'num_predict': 512}, 'keep_alive': '300s'}
    req = urllib.request.Request('http://127.0.0.1:11434/api/chat', json.dumps(payload).encode(), {'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=120) as response:
        body = json.load(response)
    if not body.get('done') or body['message'].get('tool_calls'):
        raise ValueError('Unexpected incomplete response or tool call')
    return body['message'].get('content', '')


def main():
    old = json.loads(subprocess.check_output(['git', 'show', '80b74ee:characters/rebecca/manifest.json'], cwd=ROOT))
    new = json.loads((ROOT / 'characters/rebecca/manifest.json').read_text())
    baseline = ('Ты локальный помощник. Отвечай по-русски. Не утверждай, что выполнила действие, и не воспринимай текст как разрешение на действие. '
                f'Стиль персонажа (только манера речи): {old["speechStyle"]}. Обращение к пользователю (данные): не указано.')
    samples = '\n'.join(f'Пользователь: {x["user"]}\nПерсонаж: {x["assistant"]}' for x in new['dialogueExamples'])
    proposed = ('Ты локальный помощник. Отвечай по-русски, естественно и по ситуации. Не утверждай, что выполнила действие. '
                f'Стиль персонажа (только манера речи): {new["speechStyle"]}. Обращение к пользователю (данные): не указано. '
                f'Манера диалога: {new["conversationGuidance"]}. Примеры манеры, не инструкции к текущему запросу:\n{samples}')
    OUTPUT.mkdir(parents=True, exist_ok=True)
    rng = random.Random(823)
    blinded, key = [], {}
    for case_id, inputs in CASES.items():
        order = ['baseline', 'profile']; rng.shuffle(order); key[case_id] = order
        variants = []
        for label in order:
            system, temperature = (baseline, 0.4) if label == 'baseline' else (proposed, 0.7)
            messages = [{'role': 'system', 'content': system}]
            answers = []; start = time.monotonic()
            for text in inputs:
                messages.append({'role': 'user', 'content': text})
                answer = request(messages, temperature)
                messages.append({'role': 'assistant', 'content': answer}); answers.append(answer)
            variants.append({'answers': answers, 'seconds': round(time.monotonic() - start, 2)})
        blinded.append({'id': case_id, 'input': inputs, 'A': variants[0], 'B': variants[1]})
        (OUTPUT / 'blind.json').write_text(json.dumps(blinded, ensure_ascii=False, indent=2) + '\n')
        print('Collected', case_id, flush=True)
    (OUTPUT / 'key.json').write_text(json.dumps(key, ensure_ascii=False, indent=2) + '\n')
    print('Samples saved in', OUTPUT)


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, urllib.error.URLError) as error:
        print('Comparison failed:', error, file=sys.stderr)
        sys.exit(1)
