# A1 acceptance matrix — voice input, hold and lock

Status: fixed before implementation, 2026-11-12. Contract: `docs/voice-input.md`
and `docs/next-phases-contract.md` (A1). Thresholds and expected effects in this
file are not changed after a failed run. New evidence is appended with date,
request/revision IDs and PASS/FAIL/NOT TESTED; a failed item is never reworded
into a pass.

Source labels: **core** = pure Core test, **synthetic-audio** = generated clip,
**fake-clock** = injected clock, **fake-device** = injected permission/device
events, **live-model** = real local Ollama, **manual** = real microphone/app,
**source** = static inspection (supporting evidence only, never a substitute for
behavior).

## 1. Fixed corpus and gates (locked before any engine answer)

The corpus text is `tests/fixtures/voice/corpus.json`; generation is
`scripts/voice-corpus.py`. It contains 20 Russian clips with numbers, terms,
silence, deterministic noise, dates/currency, Latin/API terms and long
subordinate constructions. The generated `manifest.lock.json` records
`expected_normalized`, duration and SHA-256 before an engine is benchmarked.
Synthetic clips are labelled separately from manual microphone tests.

| Gate | Threshold | Result |
|---|---|---|
| Clean WER on the fixed clean clips | ≤ 15% | NOT TESTED |
| Noisy WER | reported separately, not merged with clean | NOT TESTED |
| p95 first partial after end of first speech phrase | ≤ 2 s on the warm chosen engine | NOT TESTED |
| Cold start | measured and shown separately | NOT TESTED |
| Dictation length | 5 min with warning before stop | NOT TESTED |
| ASR queue | bounded; visible “распознаю”, no unbounded RAM | NOT TESTED |

## 2. A1.01 — ASR spike and contract

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| A1.01-C01 | `docs/voice-input.md` defines capture states, `TranscriptEvent`, draft edit policy, gesture/accessibility and safety invariants before code. | Section 3–7 of the contract. | docs | PASS 2026-11-12 |
| A1.01-C02 | 20 fixed Russian clips with numbers/terms/silence/noise, deliberately harder than simple phrases (subordinate clauses, dates/times, numerals, Latin/API terms); expected text is locked. | `tests/fixtures/voice/corpus.json`, `tests/fixtures/voice/manifest.lock.json` (SHA-256 `06359c3d…`, 20 clips, 111.01 s total), `scripts/voice-corpus.py --verify`. | synthetic-audio | PASS 2026-11-12 — deterministic regeneration PASS |
| A1.01-C03 | Actual Ollama backend is tested with the chosen chat model; file transcription and transport limits are documented. | 2026-11-12: `gemma4:e4b` WAV in `images` transcribed a 5.18 s clip correctly (warm 1.76 s and 0.65 s); `audio` field was ignored; no partial endpoint. | live-model | PASS for file fallback; NOT a streaming pass |
| A1.01-C04 | A specialized local streaming ASR is measured on the same Russian clip: partial latency, WER, cold start, RAM. | macOS Speech on-device probe: `ru-RU` supported, on-device true, auth `notDetermined`; standalone harness `.build/a1-speech --check` PASS. No measurement because permission was not granted. whisper.cpp absent. | source | BLOCKED — permission required; harness ready |
| A1.01-C05 | Engine is selected by the contract, with an explicit limitation if streaming is unsupported. | Not selected; section 10 of the contract asks the user. | docs | BLOCKED |
| A1.01-C06 | Concurrent chat policy is defined; no silent model unload. | macOS Speech does not use Ollama; Gemma fallback rule is documented. | docs | PASS for design; live contention NOT TESTED |

**A1.01 overall: BLOCKED.** C04/C05 cannot pass without the user's engine and
microphone-permission decision. The Gemma audio result is useful evidence but
does not satisfy the streaming gate.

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
| 2026-11-12 | `spikes/a1-speech` built; `--check` printed `ru-RU available: true`, on-device true, auth 0 and exited 0 without prompting. | harness ready; measurement blocked |
| 2026-11-12 | `scripts/voice-score.py` perfect/bad fixture runs: PASS then FAIL on silence insertions; result JSON parsed. | scorer logic checked |
| 2026-11-12 | `whisper-cli`/`whisper-cpp` absent; no Russian model. | not installed |

## 8. Blockers

1. **Engine decision:** choose macOS Speech on-device (recommended) or approve a
   whisper.cpp install/model download. No A1.01 PASS without a measured
   specialized streaming engine.
2. **Permission:** the first Speech/microphone authorization needs the user at
   the Mac; it cannot be granted by the agent.
3. **Shared files:** another agent is changing D1 files in this worktree. A1
   UI/lifecycle/settings integration must wait for owner agreement, or be
   delivered as an isolated patch that the integrator applies.
