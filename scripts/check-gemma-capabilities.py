#!/usr/bin/env python3
"""Probe the real Ollama runtime for Gemma 4 E4B capability claims.

Every check sends a real local request. Responses are saved without base64
payloads. A failed mandatory capability is reported as a blocker, not PASS.
"""
import argparse
import base64
import hashlib
import http.client
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OLLAMA = 'http://127.0.0.1:11434'
FIXTURES = ROOT / '.build/model-comparison/fixtures'


def request_json(path, payload=None, timeout=180):
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(OLLAMA + path, data=data, headers={'Content-Type': 'application/json'})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.load(response)


def stream(payload, timeout=180):
    request = urllib.request.Request(OLLAMA + '/api/chat', data=json.dumps(payload).encode(),
                                     headers={'Content-Type': 'application/json'})
    started = time.monotonic()
    first_text = None
    chunks = 0
    text = ''
    thinking = ''
    final = {}
    with urllib.request.urlopen(request, timeout=timeout) as response:
        for raw in response:
            try:
                item = json.loads(raw)
            except ValueError:
                continue
            message = item.get('message') or {}
            delta = message.get('content') or ''
            if delta:
                chunks += 1
                if first_text is None:
                    first_text = time.monotonic()
                text += delta
            thinking += message.get('thinking') or ''
            if item.get('done'):
                final = item
    finished = time.monotonic()
    return {
        'text': text,
        'thinking': thinking,
        'chunks': chunks,
        'ttft_ms': round(((first_text or finished) - started) * 1000, 3),
        'total_ms': round((finished - started) * 1000, 3),
        'prompt_eval_count': final.get('prompt_eval_count'),
        'eval_count': final.get('eval_count'),
        'eval_duration_ns': final.get('eval_duration'),
        'load_duration_ns': final.get('load_duration'),
        'tokens_per_second': (round(final['eval_count'] * 1_000_000_000 / final['eval_duration'], 3)
                              if final.get('eval_count') and final.get('eval_duration') else None),
        'done_reason': final.get('done_reason'),
    }


def ensure_fixtures():
    FIXTURES.mkdir(parents=True, exist_ok=True)
    image = FIXTURES / 'ocr-ru.png'
    audio = FIXTURES / 'voice-ru.wav'
    if not image.exists():
        subprocess.run(['xcrun', 'swift', str(ROOT / 'scripts/make-image-fixture.swift'), str(image), 'РЕБЕККА-742'],
                       cwd=ROOT, check=True)
    if not audio.exists():
        subprocess.run(['sh', str(ROOT / 'scripts/make-audio-fixture.sh'), str(FIXTURES)], cwd=ROOT, check=True)
    return image, audio


def model_entry(model):
    tags = request_json('/api/tags')
    for item in tags.get('models', []):
        if item.get('name') == model or item.get('name') == model + ':latest':
            return item
    return None


def usage_ok(result):
    return bool(result.get('prompt_eval_count')) and bool(result.get('eval_count'))


def content_contains(text, expected):
    lowered = text.casefold()
    return any(value.casefold() in lowered for value in expected)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--model', default='gemma4:e4b')
    parser.add_argument('--output', default='.build/model-comparison/gemma-capabilities')
    args = parser.parse_args()
    output = ROOT / args.output
    output.mkdir(parents=True, exist_ok=True)
    entry = model_entry(args.model)
    if not entry:
        print(f'BLOCKER: model {args.model} is not installed', file=sys.stderr)
        return 2
    results = {'model': args.model, 'runtime': {}, 'checks': {}}
    results['runtime']['tags'] = entry
    results['runtime']['show'] = subprocess.run(['ollama', 'show', args.model], capture_output=True, text=True).stdout
    results['runtime']['version'] = subprocess.run(['ollama', '--version'], capture_output=True, text=True).stdout.strip()
    image, audio = ensure_fixtures()
    results['fixtures'] = {
        'image': {'path': str(image), 'bytes': image.stat().st_size, 'sha256': hashlib.sha256(image.read_bytes()).hexdigest()},
        'audio': {'path': str(audio), 'bytes': audio.stat().st_size, 'sha256': hashlib.sha256(audio.read_bytes()).hexdigest()},
    }

    def run(name, payload, mandatory=True):
        record = {'mandatory': mandatory, 'started_at': time.time()}
        try:
            result = stream(payload)
            record.update({'ok': bool(result.get('text', '').strip()), **result})
        except Exception as error:  # noqa: BLE001 - execute all capability probes
            record.update({'ok': False, 'error': f'{type(error).__name__}: {error}'})
        results['checks'][name] = record
        print(f"{'PASS' if record.get('ok') else 'FAIL'}: {name}", flush=True)
        return record

    text = run('text', {
        'model': args.model, 'stream': True, 'think': False, 'keep_alive': '300s',
        'messages': [{'role': 'user', 'content': 'Ответь по-русски одним коротким предложением: ты готова?'}],
        'options': {'num_ctx': 8192, 'num_predict': 64, 'temperature': 0.7},
    })
    text['usage_ok'] = usage_ok(text)
    if not text['usage_ok']:
        text['ok'] = False

    tools = run('tools', {
        'model': args.model, 'stream': False, 'think': False, 'keep_alive': '300s',
        'messages': [{'role': 'user', 'content': 'Какая погода в Париже? Используй доступный инструмент.'}],
        'tools': [{'type': 'function', 'function': {
            'name': 'get_weather', 'description': 'Get current weather for a city.',
            'parameters': {'type': 'object', 'properties': {'city': {'type': 'string'}}, 'required': ['city']}}}],
        'options': {'num_ctx': 8192, 'num_predict': 128, 'temperature': 0.1},
    }, mandatory=True)
    tools['tool_calls'] = []
    try:
        raw = request_json('/api/chat', {
            'model': args.model, 'stream': False, 'think': False, 'keep_alive': '300s',
            'messages': [{'role': 'user', 'content': 'Какая погода в Париже? Используй доступный инструмент.'}],
            'tools': [{'type': 'function', 'function': {
                'name': 'get_weather', 'description': 'Get current weather for a city.',
                'parameters': {'type': 'object', 'properties': {'city': {'type': 'string'}}, 'required': ['city']}}}],
            'options': {'num_ctx': 8192, 'num_predict': 128, 'temperature': 0.1},
        })
        tools['tool_calls'] = raw.get('message', {}).get('tool_calls') or []
        tools['ok'] = bool(tools['tool_calls']) and usage_ok(raw)
    except Exception as error:  # noqa: BLE001
        tools['error'] = f'{type(error).__name__}: {error}'

    streamed = run('streaming', {
        'model': args.model, 'stream': True, 'think': False, 'keep_alive': '300s',
        'messages': [{'role': 'user', 'content': 'Перечисли три коротких факта о Луне.'}],
        'options': {'num_ctx': 8192, 'num_predict': 128, 'temperature': 0.7},
    })
    streamed['ok'] = bool(streamed.get('ok')) and streamed.get('chunks', 0) > 1 and streamed.get('ttft_ms') is not None

    cancel = {'mandatory': True}
    try:
        connection = http.client.HTTPConnection('127.0.0.1', 11434, timeout=60)
        body = json.dumps({
            'model': args.model, 'stream': True, 'think': False, 'keep_alive': '300s',
            'messages': [{'role': 'user', 'content': 'Напиши очень длинный рассказ о дождливом городе.'}],
            'options': {'num_ctx': 8192, 'num_predict': 512, 'temperature': 0.7},
        })
        started = time.monotonic()
        connection.request('POST', '/api/chat', body=body, headers={'Content-Type': 'application/json'})
        response = connection.getresponse()
        first = response.readline()
        cancel['first_chunk_ms'] = round((time.monotonic() - started) * 1000, 3)
        connection.close()
        time.sleep(1.0)
        next_started = time.monotonic()
        probe = request_json('/api/chat', {
            'model': args.model, 'stream': False, 'think': False, 'keep_alive': '300s',
            'messages': [{'role': 'user', 'content': 'Ответь: да'}],
            'options': {'num_ctx': 8192, 'num_predict': 8},
        }, timeout=60)
        cancel['next_request_ms'] = round((time.monotonic() - next_started) * 1000, 3)
        cancel['next_text'] = probe.get('message', {}).get('content', '')
        cancel['ok'] = bool(first.strip()) and cancel['next_request_ms'] < 30000
    except Exception as error:  # noqa: BLE001
        cancel.update({'ok': False, 'error': f'{type(error).__name__}: {error}'})
    results['checks']['cancel'] = cancel
    print(f"{'PASS' if cancel.get('ok') else 'FAIL'}: cancel", flush=True)

    thinking = run('thinking_true', {
        'model': args.model, 'stream': False, 'think': True, 'keep_alive': '300s',
        'messages': [{'role': 'user', 'content': 'Сколько будет 17 * 23? Подумай и ответь.'}],
        'options': {'num_ctx': 8192, 'num_predict': 1024, 'temperature': 0.7},
    }, mandatory=False)
    thinking['thinking_present'] = bool((thinking.get('thinking') or '').strip())
    thinking['ok'] = thinking['thinking_present'] and (bool(thinking.get('text')) or bool(thinking.get('done_reason')))

    image_bytes = image.read_bytes()
    image_result = run('image_ocr', {
        'model': args.model, 'stream': False, 'think': False, 'keep_alive': '300s',
        'messages': [{'role': 'user', 'content': 'Что написано на изображении? Назови только текст.',
                      'images': [base64.b64encode(image_bytes).decode()]}],
        'options': {'num_ctx': 8192, 'num_predict': 64, 'temperature': 0.1},
    })
    image_result['expected'] = ['742', 'РЕБЕККА']
    image_result['ok'] = bool(image_result.get('ok')) and content_contains(image_result.get('text', ''), image_result['expected'])

    audio_bytes = audio.read_bytes()
    audio_native = run('audio_native_images', {
        'model': args.model, 'stream': False, 'think': False, 'keep_alive': '300s',
        'messages': [{'role': 'user', 'content': 'Расшифруй русскую речь. Назови код из записи.',
                      'images': [base64.b64encode(audio_bytes).decode()]}],
        'options': {'num_ctx': 8192, 'num_predict': 128, 'temperature': 0.1},
    })
    audio_native['expected'] = ['742', 'семьсот сорок два', 'сорок два']
    audio_native['ok'] = bool(audio_native.get('ok')) and content_contains(audio_native.get('text', ''), audio_native['expected'])

    audio_v1 = {'mandatory': False}
    try:
        payload = {
            'model': args.model, 'stream': False,
            'messages': [{'role': 'user', 'content': [
                {'type': 'text', 'text': 'Расшифруй русскую речь. Назови код из записи.'},
                {'type': 'input_audio', 'input_audio': {'data': base64.b64encode(audio_bytes).decode(), 'format': 'wav'}},
            ]}],
            'temperature': 0.1, 'max_tokens': 128,
        }
        request = urllib.request.Request(OLLAMA + '/v1/chat/completions', data=json.dumps(payload).encode(),
                                         headers={'Content-Type': 'application/json', 'Authorization': 'Bearer ollama'})
        with urllib.request.urlopen(request, timeout=180) as response:
            body = json.load(response)
        audio_v1['text'] = body.get('choices', [{}])[0].get('message', {}).get('content', '')
        audio_v1['ok'] = content_contains(audio_v1['text'], audio_native['expected'])
    except Exception as error:  # noqa: BLE001
        audio_v1.update({'ok': False, 'error': f'{type(error).__name__}: {error}'})
    results['checks']['audio_v1_input_audio'] = audio_v1
    print(f"{'PASS' if audio_v1.get('ok') else 'FAIL'}: audio_v1_input_audio (optional fallback)", flush=True)

    results['audio_path'] = 'native_images' if audio_native.get('ok') else ('openai_input_audio' if audio_v1.get('ok') else None)
    mandatory = ['text', 'tools', 'streaming', 'cancel', 'image_ocr', 'audio_native_images']
    results['blockers'] = [name for name in mandatory if not results['checks'].get(name, {}).get('ok')]
    if results['audio_path'] is None:
        results['blockers'].append('audio')
    if not results['checks']['thinking_true'].get('thinking_present'):
        results['blockers'].append('thinking')
    results['pass'] = not results['blockers']
    output.mkdir(parents=True, exist_ok=True)
    (output / 'results.json').write_text(json.dumps(results, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({'pass': results['pass'], 'blockers': results['blockers'], 'audio_path': results['audio_path'],
                      'report': str(output / 'results.json')}, ensure_ascii=False, indent=2))
    return 0 if results['pass'] else 1


if __name__ == '__main__':
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
