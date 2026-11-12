# A1 speech spike results — 2026-11-12

Status: measured FAIL on the locked clean-WER gate. This is evidence, not an accepted engine.

## Environment and input

- Mac: macOS 27.2 (26B123), arm64; Swift 6.4.2; Ollama 0.40.15 was not used for this run.
- Engine: `SFSpeechRecognizer`, locale `ru-RU`, `requiresOnDeviceRecognition = true`, `SFSpeechAudioBufferRecognitionRequest` fed in real time (0.1 s chunks).
- Corpus: `tests/fixtures/voice/manifest.lock.json`, SHA-256 `06359c3d70b87444d0ceb39065180fcaa62000c78125f747fca98274fada7075`, 20 clips, 111.01 s; deliberately hard constructions.
- Cold clip requestID: `37EBC925-3BC9-4B10-A804-56F597D83890` (a1-01).
- Commands: `sh spikes/a1-speech/build.sh`; `.build/a1-speech --request-permission`; `python3 scripts/voice-score.py --hypotheses .build/voice-corpus/hypotheses.json --lock tests/fixtures/voice/manifest.lock.json --gate --json-out .build/voice-corpus/score.json`.
- Artifacts (ignored by git): `.build/a1-speech-run.log`, `.build/voice-corpus/hypotheses.json`, `.build/voice-corpus/score.json`.

## Gate

| Gate | Threshold | Result |
|---|---|---|
| Clean WER | ≤ 15% | **FAIL — 18.28% (34/186)** |
| Noisy WER | separate report | 15.38% (4/26) |
| Warm p95 first partial | ≤ 2 s | **PASS — 1.228 s** |
| Cold first partial | measured | 1.026 s (first clip) |
| Silence insertions | 0 | **PASS — 0** on a1-05/a1-20 |
| ASR RAM | measured | NOT MEASURED for the Speech service; harness maxRSS ≈ 17.5 MB only |
| 5-minute limit / bounded queue | tested | NOT TESTED (A1.03) |

## v2 post-hoc diagnostic (not acceptance)

After this run the user approved entity-normalized WER v2, locked in
`docs/a1-metric-v2.md` before the whisper comparison. Re-scoring these same
macOS hypotheses is diagnostic only: clean v2 **13.86% (23/166)**, noisy v2
16.67%. This does not turn the historical v1 run into a pass and is not used as
the official macOS acceptance result.

## Per-clip result

| ID | WER | First partial, s | Final, s | Reference | Hypothesis |
|---|---:|---:|---:|---|---|
| a1-01 | 0.077 | 1.026 | 5.940 | на встрече двадцать третьего ноября в девять тридцать обсуждали бюджет на следующий квартал | на встрече двадцать три ноября в девять тридцать обсуждали бюджет на следующий квартал |
| a1-02 | 0.182 | 1.026 | 6.259 | проверь что переменная окружения содержит путь к конфигурации и перезапусти сервис | проверь что переменное окружение содержит путь к конфигурации и перезапусти сервис |
| a1-03 | 0.000 | 1.041 | 7.909 | сначала я проверил журнал потом перезапустил сервис но ошибка повторилась только после обновления схемы | сначала я проверил журнал потом перезапустил сервис но ошибка повторилась только после обновления схемы |
| a1-04 | 0.571 | 1.226 | 6.479 | эндпоинт api вернул json с полем user id и кодом ошибки четыреста двадцать девять | point перевернул js poli user и кода ошибки четыреста двадцать девять |
| a1-05 | — | — | — |  |  |
| a1-06 | 0.231 | 1.033 | 5.693 | купи молоко хлеб и что нибудь к чаю если успеешь до закрытия магазина | купи молоко если что нибудь к чаю если не успеешь до закрытия магазина |
| a1-07 | 0.300 | 1.022 | 5.098 | напомни двенадцатого ноября в половине восьмого утра про собрание команды | напомни двенадцать ноября в семь тридцать утра про собрание команды |
| a1-08 | 0.300 | 0.821 | 4.184 | потратил две тысячи триста пятьдесят рублей на обед и такси | потратил два тысяча триста пятьдесят руб на обед и такси |
| a1-09 | 0.077 | 1.043 | 7.549 | пожалуйста перечитай последний абзац исправь опечатки и только после этого отправь отчет руководителю | пожалуйста перечитай последний абзац исправь опечатки только после этого отправь отчет руководителю |
| a1-10 | 0.364 | 0.825 | 4.956 | код доступа семь четыре ноль два повтори семь четыре ноль два | код доступа семь тысяча четыреста два повтори семь тысяча четыреста два |
| a1-11 | 0.222 | 0.837 | 4.575 | передай анне и михаилу что встреча переносится на пятницу | передай михаилу что встреча переносится на пятницу |
| a1-12 | 0.167 | 1.029 | 6.260 | какая сейчас загрузка процессора сколько свободной памяти и не перегревается ли ноутбук | какая сейчас загрузка процессора сколько свободной памяти не перегревается len ноутбук |
| a1-13 | 0.100 | 1.024 | 4.604 | удали временные файлы в папке загрузок но не трогай документы | удали временный файлы в папке загрузок но не трогай документы |
| a1-14 | 0.182 | 1.031 | 4.494 | создай заметку с заголовком план на неделю и добавь три пункта | создай заметку заголовком план на неделю добавь три пункта |
| a1-15 | 0.083 | 0.824 | 6.561 | во первых проверь бэкап во вторых обнови схему в третьих напиши мне | во первых проверь бы во вторых обнови схему в третьих напиши мне |
| a1-16 | 0.273 | 1.024 | 5.030 | открой документацию по swift package manager и найди раздел про плагины | открой документацию по swift pages менеджеры найди раздел про плагины |
| a1-17 | 0.000 | 0.837 | 4.312 | в комнате двадцать три стула четыре стола и одна доска | в комнате двадцать три стула четыре стола и одна доска |
| a1-18 | 0.067 | 1.025 | 5.821 | отправь письмо на почту и открой сайт примера но не переходи по ссылкам из письма | отправь письмо на почту и открой сайт примера но не переходе по ссылкам из письма |
| a1-19 | 0.077 | 1.228 | 6.162 | запиши что завтра в десять утра созвон с клиентом и подготовь короткий статус | запиши что завтра в десять утра созвон с клиентом и подготов короткий статус |
| a1-20 | — | — | — |  |  |

## Observations

- The latency gate passes comfortably; first partials arrive around 0.8–1.2 s from audio start, not from phrase end.
- Most word errors are morphology/number formatting: `23` vs `двадцать третьего`, `2350 руб.` vs `две тысячи триста пятьдесят рублей`, `7402` vs `семь четыре ноль два`, `07:30` vs `половине восьмого`. This is a real limitation of the locked word-level metric and of the engine output formatting, not a reason to change expected text after the run.
- Genuine content errors remain, especially a1-04 (`API/JSON/user_id/429` → unrelated words), a1-06 (missing `хлеб`, changed `если`), a1-11 (missing `Анне и`) and a1-16 (`Swift Package Manager` → `SWIFT Pages менеджеры`).
- Silence clips produced no text and no command; the harness reported “No speech detected”, which is expected for silence.
- The measured WER is on synthetic TTS, not real microphone speech; manual A1.05 WER is still NOT TESTED.
- Exploratory, **not the gate**: macOS 26 `DictationTranscriber` (Russian assets already installed) was run in file mode over the same 20 clips. It produced clean WER 22.04% (41/186) and noisy 19.23% (5/26), with no live partial timing (0.37 s per file is processing time, not latency). This is worse than the legacy recognizer, so the newer macOS dictation API is not selected either.

## Verdict

A1.01 is **not accepted**. The engine is not selected, A1.02–A1.05 are not started, and no TASKS checkbox is marked PASS. The next step requires a user decision: test whisper.cpp on the same corpus, accept a documented quality limitation without a gate pass, or re-lock a new corpus/metric protocol before another run.
