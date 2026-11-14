# A1 acceptance matrix — voice input, hold and lock

Status: fixed before implementation, 2026-11-12. Contract: `docs/voice-input.md`
and `docs/next-phases-contract.md` (A1). Thresholds and expected effects in this
file are not changed after a failed run. New evidence is appended with date,
request/revision IDs and PASS/FAIL/NOT TESTED; a failed item is never reworded
into a pass.

Source labels: **core** = pure Core test, **synthetic-audio** = generated clip,
**fake-clock** = injected clock, **fake-device** = injected permission/device
events, **live-model** = real local Ollama, **live-speech** = real on-device
Speech service fed synthetic audio, **live-asr** = local whisper.cpp runtime fed
synthetic audio, **manual** = real microphone/app, **source** = static inspection
(supporting evidence only, never a substitute for behavior).

## 1. Fixed corpus and gates (locked before any engine answer)

The corpus text is `tests/fixtures/voice/corpus.json`; generation is
`scripts/voice-corpus.py`. It contains 20 Russian clips with numbers, terms,
silence, deterministic noise, dates/currency, Latin/API terms and long
subordinate constructions. The generated `manifest.lock.json` records
`expected_normalized`, duration and SHA-256 before an engine is benchmarked.
Synthetic clips are labelled separately from manual microphone tests.

The gate metric is **entity-normalized WER v3**, locked in
`docs/a1-metric-v3.md` before the re-score: numbers/dates/times/currency/codes
are canonicalized on both sides, with strict time context (`два дня` is not
02:00) and currency symbols. v1/v2 remain diagnostics, not passes.

| Gate | Threshold | Result |
|---|---|---|
| Clean WER v3 (gate) | ≤ 15% | **PASS** — bond005 3.61% (6/166), coriollon 6.63% (11/166), macOS 13.86% (23/166); bond005 selected by quality margin |
| Clean WER v1 (diagnostic) | reported, not gate | coriollon 5.91%, bond005 7.53% |
| Noisy WER | reported separately, not merged with clean | v3: coriollon 4.17% (1/24), bond005 8.33% (2/24) |
| p95 first partial after end of first speech phrase | ≤ 2 s on the warm chosen engine | **PASS** — coriollon 1.052 s, bond005 1.110 s; concurrent chat bond005 1.319 s |
| Cold start | measured and shown separately | cold first partial: coriollon 1.049 s, bond005 1.065 s; server startup 0.549/0.651 s |
| RAM | measured | server steady/max: coriollon 1.114/1.138 GB, bond005 1.114/1.133 GB; CLI child max 1.207 GB |
| Dictation length | 5 min with warning before stop | NOT TESTED (A1.03) |
| ASR queue | bounded; visible “распознаю”, no unbounded RAM | NOT TESTED (A1.03) |
| Silence | no insertions/commands | **raw FAIL** — coriollon 10 tokens, bond005 3 tokens; **energy-VAD gated PASS 0** |

## 2. A1.01 — ASR spike and contract

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| A1.01-C01 | `docs/voice-input.md` defines capture states, `TranscriptEvent`, draft edit policy, gesture/accessibility and safety invariants before code. | Section 3–7 of the contract. | docs | PASS 2026-11-12 |
| A1.01-C02 | 20 fixed Russian clips with numbers/terms/silence/noise, deliberately harder than simple phrases (subordinate clauses, dates/times, numerals, Latin/API terms); expected text is locked. | `tests/fixtures/voice/corpus.json`, `tests/fixtures/voice/manifest.lock.json` (SHA-256 `06359c3d…`, 20 clips, 111.01 s total), `scripts/voice-corpus.py --verify`. | synthetic-audio | PASS 2026-11-12 — deterministic regeneration PASS |
| A1.01-C03 | Actual Ollama backend is tested with the chosen chat model; file transcription and transport limits are documented. | 2026-11-12: `gemma4:e4b` WAV in `images` transcribed a 5.18 s clip correctly (warm 1.76 s and 0.65 s); `audio` field was ignored; no partial endpoint. | live-model | PASS for file fallback; NOT a streaming pass |
| A1.01-C04 | A specialized local streaming ASR is measured on the same Russian clips: partial latency, WER, cold start, RAM. | whisper.cpp 1.9.5, locked v3, 2026-11-13: coriollon clean WER 6.63%, bond005 3.61%; warm p95 1.052/1.110 s; cold 1.049/1.065 s; server max RSS 1.138/1.133 GB; concurrent chat bond005 1.319 s. Raw silence hallucinated (10/3 tokens); energy VAD gated to 0. | live-asr / synthetic-audio | **PASS for engine selection** |
| A1.01-C05 | Engine is selected by the contract, with an explicit limitation if streaming is unsupported. | **bond005/whisper-podlodka-turbo q8_0 selected; coriollon/whisper-large-v3-turbo-russian q8_0 backup.** Both fit the phrase-level first-partial design; A1.03 implements incremental growing-segment streaming. | docs | **PASS 2026-11-13** |
| A1.01-C06 | Concurrent chat policy is defined; no silent model unload. | bond005 measured during real `gemma4:e4b` generation: 18/18 requests with chat active, p95 1.319 s, no unload, chat completed 468 chunks. Dictation keeps its own whisper worker; chat continues. | live-asr / live-model | **PASS 2026-11-13** |

**A1.01 overall: PASS for engine selection on the v3 quality rule.** bond005
is the winner, coriollon the backup. macOS passes the current v3 gate
(13.86%) but has a clearly higher clean error count than bond005 (23 vs 6), so
the selection is a quality choice, not a claim that macOS failed. One run per
candidate; no CI/variance. The raw models hallucinate on silence, so the
capture layer must apply an energy/VAD gate before ASR; A1.02/A1.03 must
implement it and A1.05 must retest real noise and the microphone. A1.02–A1.04
are implemented but their checkboxes are open pending manual/UI verification;
A1.05 is open. Full evidence: `docs/a1-whisper-results.md`.

## 3. A1.02 — shared microphone capture

Implemented 2026-11-13: Core `AudioCaptureSession` actor + `AudioCapturePort`/`CaptureClock` and `AudioCaptureAdapter` (AVAudioEngine). Tests: `sh tests/A1VoiceCapture/run.sh` — **48 PASS, 0 FAIL** on fake port/clock. Real microphone permission/headset checks remain manual for A1.05.

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| A1.02-S01 | One owner: dictation vs lecture conflict is rejected without stopping the first capture. | `one-owner` test: second start rejected, first remains recording, one port start. | core | PASS 2026-11-12 |
| A1.02-S02 | No capture before an explicit user action. | Idle test: zero port starts and no permission request before `start`. | core | PASS 2026-11-12 |
| A1.02-S03 | Denied/revoked permission stops capture and keeps the draft. | Denied/notDetermined tests + port `.permissionRevoked`; no engine start, terminal error. | fake-device | PASS 2026-11-12 |
| A1.02-S04 | Unplug, audio interruption and app exit stop audio + worker. | Fake `.interrupted`/`.deviceUnavailable` + `shutdown`; port cancel, idle, late final ignored. | fake-device | PASS 2026-11-12 |
| A1.02-S05 | Late callback from an old `requestID` cannot mutate the new session. | Stale final ignored; matching final accepted. | core | PASS 2026-11-12 |
| A1.02-S06 | Audio is not logged; temporary files are removed. | Core stores only request/text events and creates no file/log sink; adapter has no print/NSLog/os_log; `FileHandle.nullDevice` is only process output redirection, not speech logging; audio frames are transient. | core/source | PASS 2026-11-13 |
| A1.02-S07 | Real permission prompt, device unplug and headset change. | Manual app run with a real microphone. | manual | NOT TESTED — deferred to A1.05 |

## 4. A1.03 — recognition stream

Implemented 2026-11-13: Core `RecognitionStream` (VAD, bounded growing segments, generation-guarded revision partials, idempotent finish) + `WhisperServerSegmentRecognizer` (serialized local whisper-server HTTP) + `VoiceRuntime` composition. Tests: `sh tests/A1VoiceRecognition/run.sh` — **21 PASS**; adapter smoke/concurrency/lifecycle PASS. UI “распознаю”/insertion is A1.04.

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| A1.03-S01 | Partial replaces the same segment by revision; no duplicated words at chunk boundaries. | RecognitionStream re-recognizes the growing segment; partial revisions strictly increase, one requestID; VAD segment final joins once (`слово слово`, not duplicated partials). | core | PASS 2026-11-12 |
| A1.03-S02 | Finalization replaces the last partial and is idempotent for the same `requestID`. | First `finish` returns full text; second returns nil; session emits one final and returns idle. | core | PASS 2026-11-12 |
| A1.03-S03 | Silence produces no command and no auto-submit. | 0.6 s silence: no recognizer call, no final text; session capture tests cover deadline silence. | synthetic-audio | PASS 2026-11-12 |
| A1.03-S04 | Backlog is bounded and the UI shows “распознаю”; stop is honest when the bound is hit. | Slow recognizer: call count bounded, samples ≤24k; segment cap 30 s; no concurrent partial queue. UI indicator is A1.04. | core | PASS core; UI NOT TESTED |
| A1.03-S05 | 5-minute limit warns before stop and finalizes, without hidden truncation. | AudioCaptureSession fake clock 4:45/5:00 (A1.02); 20,000-char transcript returned intact by RecognitionStream. | fake-clock | PASS 2026-11-12 |
| A1.03-S06 | Temporary audio is cleaned after finalize/cancel/error and never contains logged speech. | Real adapter smoke: `audio temp files after recognize: false`; no print/NSLog/os_log speech logging; `FileHandle.nullDevice` only redirects child output; unique temp WAV deleted in `defer`/cancel. | core/source | PASS 2026-11-13 |
| A1.03-S07 | Real first-partial latency and WER on the fixed corpus. | Real `RecognitionStream` feed (bond005, prewarmed): first partial 1.96–2.42 s from start; **p95 after first phrase end 1.419 s** (18 speech clips), 30 s continuous segment last partial 29.682 s; WER v3 3.61%. | live | PASS 2026-11-13; 5-min real session NOT TESTED |

**A1.03 implementation evidence: PASS 2026-11-13; checkbox remains open pending manual/UI checks.** The app UI
now starts the session through A1.04, but real-mic verification is A1.05. Runtime and model are bundled in the release app under `Contents/Resources/whisper`; `VoiceRuntime` falls back to `REBECCAI_WHISPER_SERVER`/`REBECCAI_WHISPER_MODEL` for development and returns unavailable if both are missing.

## 5. A1.04 — gesture and draft

Implemented 2026-11-13: `VoiceDraftSession`/`MicGesturePolicy`, `VoiceChatController`, `MicHoldButton`/status view, ChatInput selection callback, MascotMenuView wiring. Draft/lock tests: `sh tests/A1VoiceDraft/run.sh` — **24 PASS**. App build PASS. Real gesture/mic needs hardware and A1.05.

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| A1.04-S01 | Text is visible during recording; release leaves a draft and never sends. | Controller writes partial/final to the existing text binding; no `send()` call exists in the voice path; draft tests cover partial/final; app build PASS. Manual live text NOT TESTED. | core/UI | PASS logic; manual NOT TESTED |
| A1.04-S02 | Existing draft and manual edit survive partial/final updates. | Draft tests: partial/final replacement, manual suffix preserved, edited voice region not duplicated, final appends only the new suffix. | core/UI | PASS 2026-11-13 |
| A1.04-S03 | Cancel restores the original draft, not history; manual edits are not overwritten. | Draft tests: selection restore, emoji/UTF-16, cancel keeps manual edit, late final after cancel ignored; controller drops cross-chat restore. | core/UI | PASS 2026-11-13 |
| A1.04-S04 | Focus/window/chat change and late final do not insert into another chat. | `VoiceDraftSession` rejects wrong request/chat IDs; controller drops final when `chat.sessionID` changed and shows notice; chat close cancels via `onDisappear`. Live window switch NOT TESTED. | core/UI | PASS policy; live NOT TESTED |
| A1.04-S05 | Hold, 40 pt drag-up lock, release, Stop, Esc and keyboard/VoiceOver toggle work. | `MicGesturePolicy` 39/40/41 tests; `MicHoldButton` has drag, Space/Return, accessibility actions, Stop/Cancel; Esc cancels via `handleEscape`. Manual gesture NOT TESTED. | manual | NOT TESTED — A1.05 |
| A1.04-S06 | Persistent mic indicator shows state/time and is not hidden by other panes. | `VoiceCaptureStatusView` shows state, elapsed, level, Stop/Cancel while active. Manual visual check NOT TESTED. | manual | NOT TESTED — A1.05 |

**A1.04 implementation evidence: PASS 2026-11-13; checkbox remains open for hardware gesture/mic.** A1.05 runs the real hold/lock/stop/cancel and permission/headset checks. The runtime must be available via bundle or
`REBECCAI_WHISPER_SERVER`/`REBECCAI_WHISPER_MODEL`; otherwise the mic control is
disabled with an honest tooltip.

## 6. A1.05 — phase acceptance and L1 port

Automated evidence and a clean full `check.sh` are complete; manual
microphone/hardware remains open. A1.05 is **not accepted yet**.

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| A1.05-S01 | 20 clips and all gates from section 1 are run with cold/warm results separated. | Production pipeline (VAD + whisper adapter) on all 20 clips after concurrency fixes: clean WER v3 3.61% (6/166), noisy 8.33%, silence 0. Real `RecognitionStream` latency p95 after phrase end 1.419 s; 30 s segment last partial 29.682 s. `tests/A1VoiceWhisper --pipeline/--latency20`; artifacts `.build/a1-whisper/`. | live | PASS 2026-11-13; 5-min real session NOT TESTED |
| A1.05-S02 | Manual mic hold/lock/stop/cancel, permission changes and headset changes. | Real app + real microphone; checklist `docs/a1-manual.md`. | manual | NOT TESTED — needs user/hardware |
| A1.05-S03 | Chat + dictation load test; memory bounded; no silent model unload. | bond005 during real `gemma4:e4b` generation: p95 1.319 s, 18/18 samples, max RSS 1.133 GB, no unload. | manual/live | PASS 2026-11-13 (automated load) |
| A1.05-S04 | Full offline/release check passes; capture contract is stable and documented for L1. | `sh scripts/check.sh` **PASS**: 767 core, 37 fixtures, A1 48/21/24, entity 26+9, adapter, release `.app` 1.0 GB with bundled runtime/model. | build | PASS 2026-11-13 |
| A1.05-S05 | Limitations are explicit: no claim of “streaming” for a file-only backend. | A1.03 uses phrase/growing-segment recognition, not a file-only claim; limitations documented. | docs | PASS for wording only |

**A1.05 overall: NOT ACCEPTED.** Automated WER/latency/RAM/silence, full
`check.sh` and release packaging pass; real hold/lock/stop/cancel,
permission/headset changes remain manual. L1 receives the
stable `AudioCaptureSession` port (`owner: .lecture`) and must not create a
second capture service.

## 7. Evidence log

| Date | Evidence | Result |
|---|---|---|
| 2026-11-12 | Ollama 0.40.15 `/api/show gemma4:e4b`: capabilities include `audio`. | capability label |
| 2026-11-12 | WAV in `audio` field vs text-only: both `prompt_eval_count=22`; answer did not use audio. | transport ignores `audio` |
| 2026-11-12 | WAV base64 in `images`: “Проверка связи. Встреча с командой в 9:30, код 1234.”; 1.76 s / 0.65 s warm. | file transcription works |
| 2026-11-12 | macOS Speech probe: `ru-RU` supported, on-device true, auth `notDetermined`; mic auth `notDetermined`. | candidate, no permission prompt |
| 2026-11-12 | `spikes/a1-speech` built; `--check` printed `ru-RU available: true`, on-device true, auth 0 and exited 0 without prompting. | harness ready |
| 2026-11-12 | First harness version used `SFSpeechURLRecognitionRequest`; callbacks were not pumped on a CLI run loop, so clips timed out. It produced no transcript and is discarded. | harness bug fixed before measurement |
| 2026-11-12 | Full 20-clip on-device buffer streaming; cold clip requestID `37EBC925-3BC9-4B10-A804-56F597D83890`; artifacts `.build/a1-speech-run.log`, `.build/voice-corpus/hypotheses.json`, `.build/voice-corpus/score.json`. | clean WER 18.28% FAIL; noisy 15.38%; p95 1.228 s PASS; silence 0 PASS |
| 2026-11-12 | Exploratory, not gate: macOS 26 `DictationTranscriber` (ru_RU installed), file mode, same 20 clips. | clean WER 22.04% (41/186), noisy 19.23%; worse than SFSpeechRecognizer |
| 2026-11-12 | `scripts/voice-score.py` perfect/bad fixture runs: PASS then FAIL on silence insertions; result JSON parsed. | scorer logic checked |
| 2026-11-12 | `whisper.cpp` 1.9.5 installed via Homebrew (MIT); coriollon q8_0 and bond005 q8_0 downloaded, both 874,188,075 bytes; SHA-256 matched `ad66043c…` / `4f790d4b…`. | runtime and weights verified |
| 2026-11-13 | WER v3 full-file, 20 clips each: coriollon 6.63% (11/166), bond005 3.61% (6/166); v1 5.91% / 7.53%; noisy v3 4.17% / 8.33%. | **PASS both; bond005 winner** |
| 2026-11-12 | `whisper-server` phrase-level first partial: coriollon p95 1.052 s, bond005 1.110 s; cold 1.049/1.065 s; startup 0.549/0.651 s; max RSS 1.138/1.133 GB. | **PASS both** |
| 2026-11-12 | bond005 during real `gemma4:e4b` generation: p95 1.319 s, 18/18 samples chat-active, 468 chat chunks, no unload/error. | **PASS concurrent policy** |
| 2026-11-12 | Raw silence: coriollon 10 tokens, bond005 3 tokens; energy-VAD gate: 0 tokens, ASR not called. | raw FAIL / gated PASS; mandatory A1.03 gate |
| 2026-11-12 | `whisper-cli`/`whisper-cpp` absent before install; no Russian model present. | resolved by approved install/download |
| 2026-11-13 | P0 fixes: lock release policy, generation-guarded partials, serialized/unique-temp adapter, lifecycle/port health; A1 tests 48/21/24 and adapter concurrency/lifecycle PASS. | P0 closed |
| 2026-11-13 | Full `check.sh` after D1 commit | **PASS — 767 core, 37 fixtures, A1 48/21/24, entity 26+9, adapter, release 1.0 GB** |
| 2026-11-13 | Real `RecognitionStream` latency20: first partial 1.96–2.42 s from start; p95 after first phrase end 1.419 s; 30 s last partial 29.682 s. | latency PASS; 5-min live NOT TESTED |
| 2026-11-14 | Manual audio-route check after releasing AVAudioEngine: Bluetooth music returns to normal without quitting the app. | **PASS — user confirmation** |
| 2026-11-14 | Final `sh scripts/check.sh` after audio-route fix | **PASS — 767 core, 37 fixtures, A1 48/21/24, entity 26+9, adapter, release 1.0 GB**; log `.build/a1-audio-route-check.log` |

## 8. Blockers

1. **Manual microphone/hardware only:** real hold/drag-up lock/release/Stop/Esc,
   permission denied/revoked, headset unplug/change and VoiceOver remain NOT
   TESTED. The app and bundled runtime are built; the user will run these after
   the automated phase work.
2. **Silence/real noise:** raw models hallucinate on silence; the capture
   energy/VAD gate produced 0 insertions in the fixed corpus. A real noisy
   environment still needs the A1.05 manual check. This is a requirement, not a
   model feature.
3. **Microphone permission:** the app asks only on the first explicit mic
   gesture; macOS permission is still `notDetermined` until the user grants it.
4. **5-minute real session:** the deadline is covered by fake-clock tests; a
   real 5-minute session was not run. The 30 s continuous segment passed.
