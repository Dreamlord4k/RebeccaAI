#!/usr/bin/env python3
"""Unit tests for the locked A1 WER v2 entity canonicalizer."""

from __future__ import annotations

import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("voice_entities", ROOT / "scripts/voice-entities-v3.py")
if spec is None or spec.loader is None:
    raise SystemExit("cannot load scripts/voice-entities.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
canon = module.canonicalize

CASES = [
    ("23 ноября", "двадцать третьего ноября", "23.11"),
    ("12 ноября", "двенадцатого ноября", "12.11"),
    ("23-го ноября", "23 ноября", "23.11"),
    ("9:30", "в девять тридцать", "09:30"),
    ("07:30", "в половине восьмого", "07:30"),
    ("10:00", "в десять утра", "10:00"),
    ("10:00", "в 10 утра", "10:00"),
    ("2350 рублей", "2350 руб.", "2350 RUB"),
    ("2350 рублей", "две тысячи триста пятьдесят рублей", "2350 RUB"),
    ("7402", "семь четыре ноль два", "7402"),
    ("7402", "семь тысяча четыреста два", "7402"),
    ("23 стула", "двадцать три стула", "23 стула"),
    ("4 стола", "четыре стола", "4 стола"),
    ("1 доска", "одна доска", "1 доска"),
    ("429", "четыреста двадцать девять", "429"),
    ("2024", "две тысячи двадцать четыре", "2024"),
    ("1000", "тысяча", "1000"),
    ("120", "сто двадцать", "120"),
    ("0", "ноль", "0"),
    ("2 дня", "два дня", "2 дня"),
    ("25 стульев", "двадцать пять стульев", "25 стульев"),
    ("20 %", "20%", "20 %"),
    ("20 %", "20 процентов", "20 %"),
    ("2350 RUB", "2350 ₽", "2350 RUB"),
    ("user id", "user_id", "user id"),
    ("api json", "API JSON", "api json"),
]
NEGATIVE = [
    ("23", "24"),
    ("09:30", "09:40"),
    ("2350 RUB", "2300 RUB"),
    ("7402", "7042"),
    ("12.11", "13.11"),
    ("23.11", "23.10"),
    ("10:00", "11:00"),
    ("09:30", "девять тридцать"),
    ("2 дня", "2 часа"),
]


def main() -> int:
    failures = 0
    for left, right, expected in CASES:
        lvalue, rvalue = canon(left), canon(right)
        if lvalue != expected or rvalue != expected:
            failures += 1
            print(f"FAIL equivalence: {left!r} -> {lvalue!r}; "
                  f"{right!r} -> {rvalue!r}; expected {expected!r}")
    for left, right in NEGATIVE:
        lvalue, rvalue = canon(left), canon(right)
        if lvalue == rvalue:
            failures += 1
            print(f"FAIL negative: {left!r} and {right!r} both -> {lvalue!r}")
    if failures:
        print(f"FAILED: {failures}")
        return 1
    print(f"PASS voice entity canonicalizer: {len(CASES)} equivalences, "
          f"{len(NEGATIVE)} negatives")
    return 0


if __name__ == "__main__":
    sys.exit(main())
