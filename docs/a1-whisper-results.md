# A1 whisper comparison — 2026-11-12

Status: re-scored under the locked entity-normalized WER v3 (`docs/a1-metric-v3.md`) on 2026-11-13. Both models pass WER and latency; bond005 is the winner, coriollon is the backup. A1.02–A1.04 are implemented with open checkboxes pending manual checks; A1.05 is open.

## Models

| Role | Upstream | GGML repo | File | Size | SHA-256 | License |
|---|---|---|---|---:|---|---|
| Winner | `bond005/whisper-podlodka-turbo` | `JoaoZaokk/whisper-podlodka-turbo-ggml` | `ggml-whisper-podlodka-turbo-q8_0.bin` | 874,188,075 | `4f790d4b6f402815e902d95146f67b083330ea6d4b6baf7d9873c2ea1f48d930` | Apache-2.0 |
| Backup | `coriollon/whisper-large-v3-turbo-russian` | `baykart/whisper-large-v3-turbo-russian-q8_0-ggml` | `model.bin` | 874,188,075 | `ad66043c436d919587fa96e3c2c1bcd9d1b8c9c0e81bb76531d38389a840deeb` | Apache-2.0 |

Runtime: Homebrew `whisper.cpp` 1.9.5 (MIT), `whisper-cli`/`whisper-server`, Metal, 16 kHz mono WAV, `-l ru`. SHA-256 matched the Hugging Face LFS values before the runs. v3 re-score 2026-11-13 kept the same corpus results; real `RecognitionStream` latency is reported below.

## Gate (v3)

| Metric | coriollon | bond005 | Threshold | Verdict |
|---|---:|---:|---|---|
| Clean WER v3 | 6.63% (11/166) | 3.61% (6/166) | ≤ 15% | **PASS both** |
| Clean WER v1 (diagnostic) | 5.91% | 7.53% | not gate | diagnostic |
| Noisy WER v3 | 4.17% (1/24) | 8.33% (2/24) | separate | reported |
| Warm p95 first partial | 1.052 s | 1.110 s | ≤ 2 s | **PASS both** |
| Cold first partial | 1.049 s | 1.065 s | measured | reported |
| Server startup | 0.549 s | 0.651 s | measured | reported |
| Server RSS steady / max | 1.114 / 1.138 GB | 1.114 / 1.133 GB | measured | reported |
| CLI max child RSS | 1.207 GB | 1.207 GB | measured | reported |
| Concurrent chat p95 | not run | **1.319 s** | ≤ 2 s | **PASS** (18/18 samples, chat active) |
| Real growing-stream p95 after first phrase | not run | **1.419 s** | ≤ 2 s | **PASS** (18 speech clips) |
| Raw silence inserted tokens | 10 | 3 | model raw | **FAIL raw** |
| Energy-VAD silence insertions | 0 | 0 | 0 | **PASS gated** |

The raw models hallucinate text on silence. A mandatory capture-layer energy/VAD gate prevented any ASR call for the silence clips. This is a hard A1.02/A1.03 requirement, not a model feature.

Combined gate: `python3 tests/A1Voice/combine_gate.py --score .../score-v3.json --latency .../latency.json --out .../gate.json` → **PASS both**. `voice-score.py --gate` alone cannot pass a text-only file because no first partial is present; the combined verdict is the selection gate.

## Winner

**bond005 q8_0**: clean WER v3 3.61%, warm p95 1.110 s, concurrent-chat p95 1.319 s, max server RSS 1.133 GB. It has fewer clean errors than coriollon (6 vs 11 on 166 canonical tokens), better Latin/API handling, and passed all measured gates. **coriollon q8_0** is the backup: clean WER v3 6.63%, p95 1.052 s, better noisy WER (4.17% vs 8.33%) but more clean errors.

Selection follows the user rule: both pass WER and latency, so the lower clean WER wins; the other is recorded as backup.

## Per-clip WER v3

| ID | coriollon | bond005 |
|---|---:|---:|
| a1-01 | 0.0% | 0.0% |
| a1-02 | 18.2% | 18.2% |
| a1-03 | 0.0% | 0.0% |
| a1-04 | 58.3% | 25.0% |
| a1-05 | silence | silence |
| a1-06 | 0.0% | 7.7% |
| a1-07 | 0.0% | 0.0% |
| a1-08 | 0.0% | 0.0% |
| a1-09 | 0.0% | 0.0% |
| a1-10 | 0.0% | 0.0% |
| a1-11 | 11.1% | 0.0% |
| a1-12 | 8.3% | 8.3% |
| a1-13 | 0.0% | 0.0% |
| a1-14 | 0.0% | 0.0% |
| a1-15 | 0.0% | 0.0% |
| a1-16 | 0.0% | 0.0% |
| a1-17 | 0.0% | 0.0% |
| a1-18 | 0.0% | 0.0% |
| a1-19 | 9.1% | 9.1% |
| a1-20 | silence | silence |

All other speech clips have 0 WER v3 errors; a1-06 and a1-19 are the noisy group.

### a1-02

- reference: `проверь что переменная окружения содержит путь к конфигурации и перезапусти сервис`
- coriollon (2/11): `проверь что переменное окружение содержит путь к конфигурации и перезапусти сервис`
- bond005 (2/11): `проверь что переменное окружение содержит путь к конфигурации и перезапусти сервис`

### a1-04

- reference: `эндпоинт api вернул json с полем user id и кодом ошибки 429`
- coriollon (7/12): `пентпоинт эпи вернул джей сон с полем юзера и ты кодом ошибки 429`
- bond005 (3/12): `эндпоинт эпи вернул json с полем юзерайд и кодом ошибки 429`

### a1-05

- reference: ``
- coriollon (4/0): `салют включи к чему`
- bond005 (2/0): `продолжение следует`

### a1-06

- reference: `купи молоко хлеб и что нибудь к чаю если успеешь до закрытия магазина`
- bond005 (1/13): `купи молоко хлеб и что нибудь в чаю если успеешь до закрытия магазина`

### a1-11

- reference: `передай анне и михаилу что встреча переносится на пятницу`
- coriollon (1/9): `передай анне михаилу что встреча переносится на пятницу`

### a1-12

- reference: `какая сейчас загрузка процессора сколько свободной памяти и не перегревается ли ноутбук`
- coriollon (1/12): `какая сейчас загрузка процессора сколько свободной памяти не перегревается ли ноутбук`
- bond005 (1/12): `какая сейчас загрузка процессора сколько свободной памяти не перегревается ли ноутбук`

### a1-19

- reference: `запиши что завтра 10:00 созвон с клиентом и подготовь короткий статус`
- coriollon (1/11): `запиши что завтра 10:00 созван с клиентом и подготовь короткий статус`
- bond005 (1/11): `запиши что завтра 10:00 созван с клиентом и подготовь короткий статус`

### a1-20

- reference: ``
- coriollon (6/0): `салют ставьте лайки подписывайтесь на канал`
- bond005 (1/0): `как`

## Raw silence behavior (capture gate required)

- a1-05 coriollon: `салют включи к чему` (4 tokens)
- a1-05 bond005: `продолжение следует` (2 tokens)
- a1-20 coriollon: `салют ставьте лайки подписывайтесь на канал` (6 tokens)
- a1-20 bond005: `как` (1 token)

With the energy gate, both silence clips are skipped entirely and produce 0 insertions.

## Artifacts and IDs

- coriollon WER runID `9236745a-9813-4c06-8010-5d93b02a7803`; first request `0ddbe33d-0816-40d8-a69c-d7d53277836b`.
- bond005 WER runID `c2f9aaec-72a2-4fa3-adc7-0dbd6bf6bbad`; first request `48c9e900-5bfa-4610-839c-57d939e3a6be`.
- `.build/a1-whisper/<model>/hypotheses.json`, `score-v3.json`, `latency.json`, `gate.json`, `meta.json`, `server.log`; real growing-stream output `.build/a1-whisper/latency20.json`; WER and latency logs in `.build/a1-whisper/`.
- Combined verdict: `.build/a1-whisper/<model>/gate.json` (both `passed: true`).
- Concurrent test: `.build/a1-whisper/bond005-concurrent/concurrent.json`; chat model `gemma4:e4b` (actual settings), 468 chunks, no error, 18/18 rows with chat active.

## Limitations

- Synthetic TTS corpus, not real microphone speech; manual A1.05 WER remains NOT TESTED.
- Phrase-level A1.01 latency and real growing-stream A1.03 latency are both reported; the real stream measured first partial 1.96–2.42 s from start and p95 1.419 s after phrase end. A 5-minute real session remains NOT TESTED.
- Raw silence hallucinations mean ASR must never be fed silence; the energy gate is a capture requirement to implement and test with real noise in A1.03/A1.05.
- One WER pass per model; no repeat/variance estimate. The corpus and v3 metric were locked before this comparison.
- a1-04 remains weak: bond005 returned `Эндпоинт-эпи вернул JSON с полем юзерайд и кодом ошибки 429` (3/12 errors); `API`/`user_id` are not preserved. The draft is editable and no auto-send occurs; term post-processing is future work, not an A1 promise.
- Server RSS is process RSS, not GPU wired memory; CLI child RSS is reported separately.
- Model packaging/app-size decision is not made; 874 MB per model, only the winner should be bundled after approval.
