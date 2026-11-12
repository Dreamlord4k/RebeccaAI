# A1 WER v2 — entity-normalized metric (historical)

Status: **historical since 2026-11-13; superseded by `docs/a1-metric-v3.md`.**

Original status: locked before the whisper comparison, 2026-11-12, with explicit user
approval. This metric is the A1 gate for the whisper model comparison. It does
not retroactively turn the earlier macOS Speech v1 run into a pass.

## Why v2

The user-facing transcript should use digits, not spelled-out number words.
The v1 word-WER penalized correct output such as `23` against the corpus text
`двадцать третьего` and `2350 руб.` against `две тысячи триста пятьдесят
рублей`. v2 canonicalizes the same numeric entity on both sides before WER, so
formatting is not an error; a wrong value still is.

v1 remains reported for every run as a diagnostic. It is never renamed to a
pass.

## Canonicalization rules

1. Lowercase, `ё → е`; punctuation, quotes, semicolons and hyphens become word
   separators. `user_id` → `user id`; `API` → `api`.
2. Russian cardinal and ordinal number words are parsed to integers:
   `двадцать третьего` → `23`, `семь тысяча четыреста два` → `7402`.
3. A sequence of spoken single digits is a code:
   `семь четыре ноль два` → `7402`.
4. Dates: day + month → `DD.MM`:
   `23 ноября` = `двадцать третьего ноября` = `23.11`;
   `двенадцатого ноября` = `12 ноября` = `12.11`.
5. Times: `9:30` = `09:30` = `девять тридцать` = `в девять тридцать`;
   `половине восьмого` = `07:30`; `в десять утра` = `10:00`.
6. Currency: `2350 руб.` = `две тысячи триста пятьдесят рублей` =
   `2350 RUB`; `процентов` → `%`.
7. `0` = `ноль`; `1000` = `тысяча`; `2024` = `две тысячи двадцать четыре`.
8. A number and a following month are one date entity; a number and a
   following currency word are one amount entity.

The canonicalizer is `scripts/voice-entities.py`; unit tests are
`tests/A1Voice/test_voice_entities.py`:

```sh
python3 tests/A1Voice/test_voice_entities.py
```

## Gate

| Gate | Threshold |
|---|---|
| Clean WER v2 on the fixed corpus | ≤ 15% |
| Warm p95 first partial | ≤ 2 s |
| Silence false insertions | 0 |
| Missing/errored clips | 0 |

Noisy WER is reported separately and is not merged into clean. Cold start,
RAM and model load time are reported separately; they do not change the WER
threshold.

## Anti-tuning rule

The canonicalizer and its tests were committed before any whisper answer. The
corpus text and expected values are not changed after a failed model run. If
the canonicalizer is wrong, a new metric version must be written and locked
before a new run; the old result stays FAIL.

## First locked-v2 results

| Model | Clean WER v2 | Noisy WER v2 | Warm p95 | Status |
|---|---:|---:|---:|---|
| bond005 q8_0 | 3.61% | 8.33% | 1.110 s | selected |
| coriollon q8_0 | 6.63% | 4.17% | 1.052 s | backup |

Details and per-clip evidence: `docs/a1-whisper-results.md`.
