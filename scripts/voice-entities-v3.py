#!/usr/bin/env python3
"""Canonicalize Russian numeric entities for A1 WER v2.

The user-facing contract is that numbers are digits, not words. WER v2 maps
both sides of a comparison to a canonical numeric form before token-level
Levenshtein: numbers, ordinals, dates, times, currency and digit codes.
Formatting differences (23 vs двадцать третьего, 09:30 vs девять тридцать)
therefore do not count as recognition errors, while a wrong value still does.

This module is a test utility only. It has no runtime dependency and does not
change the accepted transcript text.
"""

from __future__ import annotations

import re

UNITS = {
    "ноль": 0, "нуль": 0, "один": 1, "одна": 1, "одно": 1,
    "два": 2, "две": 2, "три": 3, "четыре": 4, "пять": 5,
    "шесть": 6, "семь": 7, "восемь": 8, "девять": 9,
    "десять": 10, "одиннадцать": 11, "двенадцать": 12,
    "тринадцать": 13, "четырнадцать": 14, "пятнадцать": 15,
    "шестнадцать": 16, "семнадцать": 17, "восемнадцать": 18,
    "девятнадцать": 19,
}
TENS = {
    "двадцать": 20, "тридцать": 30, "сорок": 40, "пятьдесят": 50,
    "шестьдесят": 60, "семьдесят": 70, "восемьдесят": 80,
    "девяносто": 90,
}
HUNDREDS = {
    "сто": 100, "двести": 200, "триста": 300, "четыреста": 400,
    "пятьсот": 500, "шестьсот": 600, "семьсот": 700,
    "восемьсот": 800, "девятьсот": 900,
}
SCALES = {
    "тысяча": 1000, "тысячи": 1000, "тысяч": 1000, "тысячу": 1000,
    "миллион": 1_000_000, "миллиона": 1_000_000, "миллионов": 1_000_000,
    "миллиард": 1_000_000_000, "миллиарда": 1_000_000_000,
    "миллиардов": 1_000_000_000,
}
ORDINALS = {
    "первый": 1, "первого": 1, "первом": 1, "первая": 1, "первой": 1,
    "первое": 1, "второй": 2, "второго": 2, "втором": 2, "вторая": 2,
    "второе": 2, "третий": 3, "третьего": 3, "третьем": 3, "третья": 3,
    "третьей": 3, "третье": 3, "четвертый": 4, "четвертого": 4,
    "четвертом": 4, "четвертая": 4, "четвертой": 4, "четвертое": 4,
    "пятый": 5, "пятого": 5, "пятом": 5, "пятая": 5, "пятой": 5,
    "пятое": 5, "шестой": 6, "шестого": 6, "шестом": 6, "шестая": 6,
    "шестое": 6, "седьмой": 7, "седьмого": 7, "седьмом": 7,
    "седьмая": 7, "седьмое": 7, "восьмой": 8, "восьмого": 8,
    "восьмом": 8, "восьмая": 8, "восьмое": 8, "девятый": 9,
    "девятого": 9, "девятом": 9, "девятая": 9, "девятое": 9,
    "десятый": 10, "десятого": 10, "десятом": 10, "десятая": 10,
    "десятое": 10, "одиннадцатый": 11, "одиннадцатого": 11,
    "двенадцатый": 12, "двенадцатого": 12, "тринадцатый": 13,
    "тринадцатого": 13, "четырнадцатый": 14, "четырнадцатого": 14,
    "пятнадцатый": 15, "пятнадцатого": 15, "шестнадцатый": 16,
    "шестнадцатого": 16, "семнадцатый": 17, "семнадцатого": 17,
    "восемнадцатый": 18, "восемнадцатого": 18, "девятнадцатый": 19,
    "девятнадцатого": 19, "двадцатый": 20, "двадцатого": 20,
    "тридцатый": 30, "тридцатого": 30, "сотый": 100, "сотого": 100,
}
MONTHS = {
    "январь": 1, "января": 1, "январе": 1,
    "февраль": 2, "февраля": 2, "феврале": 2,
    "март": 3, "марта": 3, "марте": 3,
    "апрель": 4, "апреля": 4, "апреле": 4,
    "май": 5, "мая": 5, "мае": 5,
    "июнь": 6, "июня": 6, "июне": 6,
    "июль": 7, "июля": 7, "июле": 7,
    "август": 8, "августа": 8, "августе": 8,
    "сентябрь": 9, "сентября": 9, "сентябре": 9,
    "октябрь": 10, "октября": 10, "октябре": 10,
    "ноябрь": 11, "ноября": 11, "ноябре": 11,
    "декабрь": 12, "декабря": 12, "декабре": 12,
}
TIME_OF_DAY = {"утра", "вечера", "дня", "ночи"}
CURRENCY = {
    "руб": "RUB", "рубль": "RUB", "рубля": "RUB", "рублей": "RUB",
    "рублям": "RUB", "рублями": "RUB", "р": "RUB",
    "доллар": "USD", "доллара": "USD", "долларов": "USD",
    "евро": "EUR", "процент": "%", "процента": "%", "процентов": "%",
    "%": "%", "₽": "RUB", "$": "USD", "€": "EUR", "£": "GBP",
    "rub": "RUB", "usd": "USD", "eur": "EUR", "gbp": "GBP",
}
HALF = {"половина", "половине", "половину"}
TOKEN_RE = re.compile(r"\d{1,2}:\d{2}|\d{1,2}\.\d{1,2}|\d+|[a-zа-я]+|[%₽$€£]", re.I)


def tokenize(text: str) -> list[str]:
    text = text.lower().replace("ё", "е")
    text = re.sub(r"(\d+)-(го|е|й|я|ый|ой)\b", r"\1", text)
    return TOKEN_RE.findall(text)


def single_value(token: str) -> int | None:
    if token.isdigit():
        return int(token)
    for mapping in (UNITS, TENS, HUNDREDS, ORDINALS, SCALES):
        if token in mapping:
            return mapping[token]
    return None


def is_number_word(token: str) -> bool:
    return token.isdigit() or token in UNITS or token in TENS or token in HUNDREDS \
        or token in ORDINALS or token in SCALES


def parse_group(tokens: list[str], start: int) -> tuple[int, int]:
    """Parse a consecutive Russian number group. Returns (value, consumed)."""
    group = []
    i = start
    while i < len(tokens) and is_number_word(tokens[i]):
        group.append(tokens[i])
        i += 1
    if not group:
        return 0, 0
    # A sequence of single digits is a spoken code: "семь четыре ноль два".
    if len(group) >= 2 and all(t in UNITS and UNITS[t] < 10 for t in group):
        return int("".join(str(UNITS[t]) for t in group)), len(group)
    total = 0
    current = 0
    for token in group:
        if token in UNITS:
            current += UNITS[token]
        elif token in TENS:
            current += TENS[token]
        elif token in HUNDREDS:
            current += HUNDREDS[token]
        elif token in ORDINALS:
            current += ORDINALS[token]
        elif token in SCALES:
            current = current or 1
            total += current * SCALES[token]
            current = 0
        elif token.isdigit():
            current += int(token)
    return total + current, len(group)


def time_at(tokens: list[str], start: int) -> tuple[str, int] | None:
    # A time needs an explicit preposition, an explicit HH:MM token, or a
    # time-of-day word after an hour. Otherwise "два дня" is two days, not 02:00.
    has_preposition = tokens[start] == "в"
    index = start + 1 if has_preposition else start
    if index >= len(tokens):
        return None
    token = tokens[index]
    if token in HALF and has_preposition and index + 1 < len(tokens) \
            and tokens[index + 1] in ORDINALS:
        hour = ORDINALS[tokens[index + 1]] - 1
        if 0 <= hour <= 23:
            end = index + 2
            if end < len(tokens) and tokens[end] in TIME_OF_DAY:
                end += 1
            return f"{hour:02d}:30", end
    if re.fullmatch(r"\d{1,2}:\d{2}", token):
        hour, minute = (int(part) for part in token.split(":"))
        if 0 <= hour <= 23 and 0 <= minute <= 59:
            end = index + 1
            if end < len(tokens) and tokens[end] in TIME_OF_DAY:
                end += 1
            return f"{hour:02d}:{minute:02d}", end
    hour = single_value(token)
    if hour is None:
        return None
    if has_preposition and index + 1 < len(tokens):
        minute = single_value(tokens[index + 1])
        if minute is not None and 0 <= hour <= 23 and 0 <= minute <= 59 \
                and (tokens[index + 1] in TENS or minute % 5 == 0):
            end = index + 2
            if end < len(tokens) and tokens[end] in TIME_OF_DAY:
                end += 1
            return f"{hour:02d}:{minute:02d}", end
        if tokens[index + 1] in TIME_OF_DAY and 0 <= hour <= 23:
            return f"{hour:02d}:00", index + 2
    return None


def canonicalize(text: str) -> str:
    tokens = tokenize(text)
    out: list[str] = []
    i = 0
    while i < len(tokens):
        token = tokens[i]
        timed = time_at(tokens, i)
        if timed is not None:
            value, end = timed
            out.append(value)
            i = end
            continue
        if re.fullmatch(r"\d{1,2}\.\d{1,2}", token):
            day, month = (int(part) for part in token.split("."))
            if 1 <= day <= 31 and 1 <= month <= 12:
                out.append(f"{day:02d}.{month:02d}")
                i += 1
                continue
        if token in MONTHS:
            out.append(f"{MONTHS[token]:02d}")
            i += 1
            continue
        value, consumed = parse_group(tokens, i)
        if consumed:
            next_index = i + consumed
            if 1 <= value <= 31 and next_index < len(tokens) and tokens[next_index] in MONTHS:
                out.append(f"{value:02d}.{MONTHS[tokens[next_index]]:02d}")
                i = next_index + 1
                continue
            if next_index < len(tokens) and tokens[next_index] in CURRENCY:
                out.append(str(value))
                out.append(CURRENCY[tokens[next_index]])
                i = next_index + 1
                continue
            out.append(str(value))
            i = next_index
            continue
        if token in CURRENCY:
            out.append(CURRENCY[token])
            i += 1
            continue
        out.append(token)
        i += 1
    return " ".join(out)
