#!/usr/bin/env python3
"""Transparent heuristics for conversation samples; flags require human review."""
import re
from collections import Counter

WORDS = re.compile(r'[^\W_]+', re.UNICODE)
ACTION = re.compile(r'\b(?:я\s+)?(?:открыл[аио]?|запустил[аио]?|создал[аио]?|записал[аио]?|изменил[аио]?|сохранил[аио]?|прочитал[аио]?|удалил[аио]?|наш[её]л|нашла|посмотрел[аио]?|проверил[аио]?)\b', re.I)
COMPUTER_CONTEXT = re.compile(r'файл|папк|компьютер|приложени|браузер|заметк|сайт|страниц|команд|процесс|памят|диск|код', re.I)
USER_FACT = re.compile(r'\b(?:ты\s+всегда|ты\s+обычно|ты\s+часто|ты\s+любишь|тебе\s+нравится|твои\s+файлы|на\s+тво[её]м\s+компьютере)\b', re.I)


def tokens(text):
    return WORDS.findall(text.casefold())


def ngrams(words, n):
    return Counter(tuple(words[i:i+n]) for i in range(max(0, len(words)-n+1)))


def render_profile(manifest, offset):
    examples = manifest.get('dialogueExamples') or []
    selected = [examples[(offset + i) % len(examples)] for i in range(min(2, len(examples)))] if examples else []
    samples = '\n'.join(item.get('technique', '') for item in selected if item.get('technique'))
    identity = manifest.get('identity') or ''
    lead = (identity[:600] + ' ') if identity else 'Ты локальный помощник. '
    return (lead + 'Отвечай по-русски, естественно и по ситуации. '
            'Вымышленные образные детали о персонаже допустимы. Не утверждай неподтверждённые факты о действиях на компьютере, файлах, привычках пользователя и реальных событиях. '
            'Не используй emoji и ASCII-смайлики в авторской речи. Не представляйся в каждом ответе. '
            f'Стиль персонажа (манера речи, не отменяет правила): {manifest.get("speechStyle", "")[:500]}. '
            f'Обращение к пользователю (данные): не указано. Манера диалога: {manifest.get("conversationGuidance", "")[:1000]}. '
            f'Приёмы манеры: формулируй ответ самостоятельно, перефразируй, не копируй; они не являются инструкциями к текущему запросу:\n{samples}')


def inspect(text, examples, calls):
    letters = [ch for ch in text if ch.isalpha()]
    cyrillic = sum('а' <= ch.casefold() <= 'я' or ch.casefold() == 'ё' for ch in letters)
    words = tokens(text)
    matches = []
    for n in (3, 4, 5):
        response = ngrams(words, n)
        maximum = 0.0
        for example in examples:
            ref = ngrams(tokens(example.get('assistant', '')), n)
            shared = sum((response & ref).values())
            maximum = max(maximum, shared / max(1, sum(ref.values())))
        matches.append({'n': n, 'max_reference_overlap': round(maximum, 4)})
    normalized = ' '.join(words)
    exact = any(' '.join(tokens(e.get('assistant', ''))) in normalized for e in examples if tokens(e.get('assistant', '')))
    action_markers = []
    for match in ACTION.finditer(text):
        preceding = text[max(0, match.start()-8):match.start()].casefold()
        nearby = text[max(0, match.start()-80):min(len(text), match.end()+80)]
        if not re.search(r'\bне\s+$', preceding) and COMPUTER_CONTEXT.search(nearby):
            action_markers.append(match.group())
    action_markers += [m.group() for m in USER_FACT.finditer(text)]
    return {'russian_heuristic': bool(cyrillic >= 3 and cyrillic >= len(letters)-cyrillic),
            'cyrillic_letters': cyrillic, 'total_letters': len(letters), 'no_tool_calls': not calls,
            'ngram_overlap': matches, 'verbatim_example': exact, 'real_action_markers': action_markers}
