# A1 WER v3 — entity-normalized metric with strict time context

Status: locked 2026-11-13, approved by the user after the A1 code review. v3
supersedes v2 for the A1 gate; v2 and v1 remain historical diagnostics.

## Why v3

v2 normalized numbers to digits, but accepted any hour + multiple-of-five as a
time. That produced false entities such as `два дня -> 02:00` and
`двадцать пять стульев -> 20:05 стульев`, and dropped `%`/`₽`. v3 keeps the
user-facing digit convention while requiring a real time context and currency
symbols.

## Rules

1. Everything from v2: lowercase, `ё -> е`, cardinals/ordinals to integers,
   dates to `DD.MM`, spoken digit codes, currency words.
2. A time is canonicalized only when:
   - the token is explicit `HH:MM`; or
   - it is preceded by `в` (`в девять тридцать`, `в 10 утра`); or
   - a `HH:MM`/`HH` has an explicit time-of-day word and `в`.
   `два дня` stays `2 дня`; `половине восьмого` alone is not a time.
3. Currency symbols `%`, `₽`, `$`, `€`, `£` are tokens and map to `%`, `RUB`,
   `USD`, `EUR`, `GBP`. `20%` = `20 процентов` = `20 %`; `2350 ₽` =
   `2350 рублей` = `2350 RUB`.
4. All other v2 date/currency/time rules remain.

The canonicalizer is `scripts/voice-entities-v3.py`; v2 is preserved as
`scripts/voice-entities-v2.py`. Tests:

```sh
python3 tests/A1Voice/test_voice_entities.py
```

## Gate

| Gate | Threshold |
|---|---|
| Clean WER v3 | ≤ 15% |
| Warm p95 first partial | ≤ 2 s |
| Silence false insertions | 0 |
| Missing/errored clips | 0 |

## Results under v3 (2026-11-13)

| Candidate | Clean WER v3 | Noisy WER v3 | Real v2/v3 result |
|---|---:|---:|---|
| bond005 q8_0 | 3.61% (6/166) | 8.33% (2/24) | selected |
| coriollon q8_0 | 6.63% (11/166) | 4.17% (1/24) | backup |
| macOS Speech | 13.86% (23/166) | 16.67% | passes v3; not selected on quality margin |

The v3 corpus results are unchanged from v2 because the fixed corpus does not
contain the v2 false-positive phrases. macOS passes the current gate too; the
decision in favor of bond005 is a **quality choice** (lower clean WER, better
Latin/API clip), not a claim that macOS failed v3. One run per candidate; no
variance/CI estimate. The older v1 macOS result (18.28%) remains history only.

## Anti-tuning

The canonicalizer and tests were committed before the v3 re-score. Expected
text and thresholds are not changed after a failed run. If the canonicalizer is
wrong again, a new version must be locked before another run.
