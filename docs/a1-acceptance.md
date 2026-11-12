# A1 acceptance matrix — voice input, hold and lock

Status: fixed before implementation, 2026-11-12. Contract: `docs/voice-input.md`
and `docs/next-phases-contract.md` (A1). Thresholds and expected effects in this
file are not changed after a failed run. New evidence is appended with date,
request/revision IDs and PASS/FAIL/NOT TESTED; a failed item is never reworded
into a pass.

Source labels: **core** = pure Core test, **synthetic-audio** = generated clip,
**fake-clock** = injected clock, **fake-device** = injected permission/device
events, **live-model** = real local Ollama, **live-speech** = real on-device
Speech service fed synthetic audio, **manual** = real microphone/app,
**source** = static inspection (supporting evidence only, never a substitute for
behavior).

## 1. Fixed corpus and gates (locked before any engine answer)

The corpus text is `tests/fixtures/voice/corpus.json`; generation is
`scripts/voice-corpus.py`. It contains 20 Russian clips with numbers, terms,
silence, deterministic noise, dates/currency, Latin/API terms and long
subordinate constructions. The generated `manifest.lock.json` records
`expected_normalized`, duration and SHA-256 before an engine is benchmarked.
Synthetic clips are labelled separately from manual microphone tests.

The gate metric is **entity-normalized WER v2**, locked in
`docs/a1-metric-v2.md` before the whisper comparison: numbers/dates/times/
currency/codes are canonicalized on both sides, so `23` and `двадцать
третьего` compare equal. v1 word-WER remains a diagnostic, not a pass.

| Gate | Threshold | Result |
|---|---|---|
| Clean WER v2 (gate) | ≤ 15% | **NOT TESTED for whisper**; macOS post-hoc 13.86% is diagnostic only, not acceptance |
| Clean WER v1 (diagnostic) | reported, not gate | macOS 18.28% (34/186) |
| Noisy WER | reported separately, not merged with clean | macOS v1 15.38% (4/26); v2 16.67% |
| p95 first partial after end of first speech phrase | ≤ 2 s on the warm chosen engine | macOS **PASS — 1.228 s warm**; cold first clip 1.026 s |
| Cold start | measured and shown separately | macOS first clip cold first partial 1.026 s, final 5.94 s; engine load not separately isolated |
| Dictation length | 5 min with warning before stop | NOT TESTED |
| ASR queue | bounded; visible “распознаю”, no unbounded RAM | NOT TESTED |
| Silence | no insertions/commands | macOS PASS — 0 insertions on two silence clips; whisper pending |

## 2. A1.01 — ASR spike and contract

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| A1.01-C01 | `docs/voice-input.md` defines capture states, `TranscriptEvent`, draft edit policy, gesture/accessibility and safety invariants before code. | Section 3–7 of the contract. | docs | PASS 2026-11-12 |
| A1.01-C02 | 20 fixed Russian clips with numbers/terms/silence/noise, deliberately harder than simple phrases (subordinate clauses, dates/times, numerals, Latin/API terms); expected text is locked. | `tests/fixtures/voice/corpus.json`, `tests/fixtures/voice/manifest.lock.json` (SHA-256 `06359c3d…`, 20 clips, 111.01 s total), `scripts/voice-corpus.py --verify`. | synthetic-audio | PASS 2026-11-12 — deterministic regeneration PASS |
| A1.01-C03 | Actual Ollama backend is tested with the chosen chat model; file transcription and transport limits are documented. | 2026-11-12: `gemma4:e4b` WAV in `images` transcribed a 5.18 s clip correctly (warm 1.76 s and 0.65 s); `audio` field was ignored; no partial endpoint. | live-model | PASS for file fallback; NOT a streaming pass |
| A1.01-C04 | A specialized local streaming ASR is measured on the same Russian clips: partial latency, WER, cold start, RAM. | macOS Speech on-device buffer streaming, 2026-11-12, 20 clips: v1 clean WER 18.28% (34/186), v2 post-hoc 13.86%, noisy v1 15.38% / v2 16.67%, cold first partial 1.026 s, warm p95 1.228 s, silence insertions 0. Harness maxRSS ~17.5 MB; Speech service RAM NOT MEASURED. v2 was locked after this run, so it is diagnostic only. | live-speech | **v1 FAIL; v2 post-hoc diagnostic; not accepted** |
| A1.01-C05 | Engine is selected by the contract, with an explicit limitation if streaming is unsupported. | macOS Speech is not accepted. The user directed a whisper.cpp comparison of coriollon q8_0 and bond005 q8_0 under the locked v2 gate; no engine is selected yet. | docs | **PENDING whisper comparison** |
| A1.01-C06 | Concurrent chat policy is defined; no silent model unload. | macOS Speech does not use Ollama; Gemma fallback rule is documented. | docs | PASS for design; live contention NOT TESTED |

**A1.01 overall: PENDING whisper comparison.** macOS Speech failed the
historical v1 gate; its v2 post-hoc score is 13.86% but was not measured under
the locked-v2 protocol, so it is not accepted. The v2 metric is now locked in
`docs/a1-metric-v2.md`; whisper coriollon q8_0 and bond005 q8_0 will be the
first locked-v2 comparison. A1.02–A1.05 remain not started.

## 3. A1.02 — shared microphone capture

Not started. The design is in `docs/voice-input.md` sections 3–4.

| ID | Criterion | Planned test | Source | Status |
|---|---|---|---|---|
| A1.02-S01 | One owner: dictation vs lecture conflict is rejected without stopping the first capture. | Fake port + two starts; inspect state and events. | core | NOT STARTED |
| A1.02-S02 | No capture before an explicit user action. | Fake permission port; assert zero starts before gesture. | core | NOT STARTED |
| A1.02-S03 | Denied/revoked permission stops capture and keeps the draft. | Fake permission transitions. | fake-device | NOT STARTED |
| A1.02-S04 | Unplug, audio interruption and app exit stop audio + worker. | Fake device/termination events; assert engine cancel and cleanup. | fake-device | NOT STARTED |
| A1.02-S05 | Late callback from an old `requestID` cannot mutate the new session. | Feed stale partial/final; assert no event accepted. | core | NOT STARTED |
| A1.02-S06 | Audio is not logged; temporary files are removed. | Temp directory inspection after finalize/cancel/error. | core | NOT STARTED |
| A1.02-S07 | Real permission prompt, device unplug and headset change. | Manual app run with a real microphone. | manual | NOT TESTED |

## 4. A1.03 — recognition stream

Not started.

| ID | Criterion | Planned test | Source | Status |
|---|---|---|---|---|
| A1.03-S01 | Partial replaces the same segment by revision; no duplicated words at chunk boundaries. | Synthetic two-chunk transcript with overlap; feed out of order. | core | NOT STARTED |
| A1.03-S02 | Finalization replaces the last partial and is idempotent for the same `requestID`. | Duplicate final event; compare draft. | core | NOT STARTED |
| A1.03-S03 | Silence produces no command and no auto-submit. | Synthetic silence clip through fake engine. | synthetic-audio | NOT STARTED |
| A1.03-S04 | Backlog is bounded and the UI shows “распознаю”; stop is honest when the bound is hit. | Fake slow recognizer + queue probes. | core | NOT STARTED |
| A1.03-S05 | 5-minute limit warns before stop and finalizes, without hidden truncation. | Fake clock at 4:45/5:00; inspect state/text. | fake-clock | NOT STARTED |
| A1.03-S06 | Temporary audio is cleaned after finalize/cancel/error and never contains logged speech. | Temp directory + audit inspection. | core | NOT STARTED |
| A1.03-S07 | Real first-partial latency and WER on the fixed corpus. | Live chosen-engine run, checkpoints per clip. | synthetic-audio/live | NOT TESTED |

## 5. A1.04 — gesture and draft

Not started. Shared UI ownership must be agreed first.

| ID | Criterion | Planned test | Source | Status |
|---|---|---|---|---|
| A1.04-S01 | Text is visible during recording; release leaves a draft and never sends. | ChatViewModel/input test with fake capture; assert `send` not called. | core/UI | NOT STARTED |
| A1.04-S02 | Existing draft and manual edit survive partial/final updates. | Seed draft, edit during capture, compare text. | core/UI | NOT STARTED |
| A1.04-S03 | Cancel restores the original draft, not history; manual edits are not overwritten. | Cancel scenarios from section 6 of the contract. | core/UI | NOT STARTED |
| A1.04-S04 | Focus/window/chat change and late final do not insert into another chat. | Change `chatSessionID` and deliver final; assert no insertion. | core/UI | NOT STARTED |
| A1.04-S05 | Hold, 40 pt drag-up lock, release, Stop, Esc and keyboard/VoiceOver toggle work. | Manual gesture test + accessibility labels. | manual | NOT TESTED |
| A1.04-S06 | Persistent mic indicator shows state/time and is not hidden by other panes. | Manual app run. | manual | NOT TESTED |

## 6. A1.05 — phase acceptance and L1 port

Not started.

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| A1.05-S01 | 20 clips and all gates from section 1 are run with cold/warm results separated. | `spikes/a1-speech` + `scripts/voice-score.py`; live chosen engine; fixed corpus; log per clip. | live | NOT TESTED |
| A1.05-S02 | Manual mic hold/lock/stop/cancel, permission changes and headset changes. | Real app + real microphone. | manual | NOT TESTED |
| A1.05-S03 | Chat + dictation load test; memory bounded; no silent model unload. | Real app under load; sampler evidence. | manual/live | NOT TESTED |
| A1.05-S04 | Full offline/release check passes; capture contract is stable and documented for L1. | `sh scripts/check.sh`; `docs/voice-input.md` handoff. | build | NOT TESTED |
| A1.05-S05 | Limitations are explicit: no claim of “streaming” for a file-only backend. | Acceptance doc review. | docs | PASS for wording only |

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
| 2026-11-12 | `whisper-cli`/`whisper-cpp` absent; no Russian model. | not installed |

## 8. Blockers

1. **WER gate failed:** macOS Speech produced 18.28% clean WER on the locked hard
   corpus, above the 15% gate. The next step is an explicit choice: test
   whisper.cpp against the same locked corpus, accept a documented limitation
   (without calling it a gate pass), or change the corpus/metric protocol in a
   new decision before another run. Do not tune expected text after this run.
2. **Microphone permission:** Speech recognition is now authorized, but the
   microphone is still `notDetermined`; A1.02/A1.05 manual capture requires the
   user to grant it in the app.
3. **Shared files:** the user assigned A1 ownership of `ChatInput`,
   `ChatViewModel`, `ApplicationController` and the settings integration points
   on 2026-11-12. In-flight D1 changes in this worktree must be committed first;
   A1 must not fold them into its commits.
