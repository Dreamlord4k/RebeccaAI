# A1 — voice input, hold and lock

Status: contract fixed before implementation, 2026-11-12. This document is the
A1 contract required by `docs/next-phases-contract.md` (A1) and
`TASKS.md` A1.01–A1.05. Acceptance evidence is in `docs/a1-acceptance.md`.

The phase is **not accepted yet**. Two decisions are open and are listed in
section 10. No A1 checkbox is marked PASS before the measured engine gate and
the real microphone scenarios are recorded.

## 1. Scope and non-goals

A1 adds explicit microphone dictation to the existing chat input:

- press and hold the mic button: capture starts, partial text appears in the
  current draft;
- drag up at least 40 pt: the capture locks, release no longer stops it;
- release before locking: stop and finalize;
- locked capture: visible Stop and Cancel; Esc cancels;
- keyboard and VoiceOver can start/stop without drag;
- transcript is always a **draft**; it is never sent automatically.

Not in A1: lecture recording (L1), system audio, screen capture, TTS, a new
chat surface, cloud ASR, or a second microphone owner. A1 does not change the
chat model, Ollama settings or tool permissions.

## 2. Engine support matrix — measured facts first

All facts below were measured on this Mac on 2026-11-12. A model capability
label is not proof that the HTTP transport accepts audio.

| Candidate | Fact | Evidence | Verdict |
|---|---|---|---|
| Ollama `gemma4:e4b` via `/api/chat` | `/api/show` reports capabilities `completion, vision, audio, tools, thinking`. | `curl /api/show` on Ollama 0.40.15. | Capability label only. |
| same | The documented `ChatMessage` has `content`, `images`, `tool_calls`; it has no `audio` field. A base64 WAV in `audio` changed neither prompt token count nor the answer (22 tokens with and without audio; the model answered “Неизвестно”). | OpenAPI `ChatMessage`; two controlled requests. | The `audio` field is ignored. |
| same | A base64 16 kHz mono WAV placed in `images` **is** transcribed. A 5.18 s synthesized Russian clip returned “Проверка связи. Встреча с командой в 9:30, код 1234.” | Warm requests: 1.76 s and 0.65 s, `prompt_eval_count=157`. | File transcription works; it is not streaming. |
| same | There is no partial/streaming ASR endpoint and no transcript event in `/api/chat`. Each request needs a complete clip. | OpenAPI paths and streaming schema. | Cannot satisfy live partial text by itself. |
| macOS Speech (`SFSpeechRecognizer`) | `ru-RU` is supported; `supportsOnDeviceRecognition == true`. Speech recognition is authorized (`auth=3`); microphone is still `notDetermined`. Buffer streaming over the fixed 20-clip corpus: v1 clean WER 18.28% (34/186), v2 post-hoc 13.86% (23/166), noisy v1 15.38% / v2 16.67%, cold first partial 1.026 s, warm p95 1.228 s, silence insertions 0. | `spikes/a1-speech` real-time buffer feed, 2026-11-12; artifacts in `.build/voice-corpus/`. | Streaming works; v1 FAIL. v2 was locked after the run, so v2 is diagnostic only; not accepted. |
| macOS 26 `DictationTranscriber` | Russian assets installed; file-mode exploratory run on the same corpus: clean v1 WER 22.04% (41/186), noisy 19.23%. No live partial timing (file processing, not dictation). | Exploratory harness, 2026-11-12; not the official gate. | Worse than the legacy recognizer; not selected. |
| whisper.cpp + bond005 q8_0 | Winner. 1.9.5, Metal, full-file v2 WER 3.61% (6/166), v1 7.53%, noisy v2 8.33%, warm p95 first partial 1.110 s, cold 1.065 s, server max RSS 1.133 GB; concurrent chat p95 1.319 s with `gemma4:e4b` active. | Homebrew `whisper-cpp` 1.9.5; model SHA-256 `4f790d4b…`; `docs/a1-whisper-results.md`. | **Selected 2026-11-12; raw silence needs capture VAD** |
| whisper.cpp + coriollon q8_0 | Backup. v2 WER 6.63% (11/166), v1 5.91%, noisy v2 4.17%, warm p95 1.052 s, cold 1.049 s, server max RSS 1.138 GB. | Model SHA-256 `ad66043c…`; `docs/a1-whisper-results.md`. | **Backup 2026-11-12** |

Measured result: macOS Speech passed latency and silence, but failed the
historical v1 clean-WER gate at 18.28% (34/186). The v2 gate was locked after
that run, so macOS v2 13.86% is a diagnostic, not acceptance. The 1.76 s /
0.65 s Gemma figures are warm file-transcription times, not the streaming gate.
The macOS Speech harness process maxRSS was about 17.5 MB; the Speech
recognition service runs out-of-process, so total ASR RAM is **not measured**.
whisper.cpp will be measured next under the locked v2 gate.

### Why Gemma audio is not the A1 streaming engine

The contract says that a backend which works only on a completed file is not a
PASS for streaming dictation. Chunking a file into 1–2 s windows would be a new
spike with boundary duplication and loss risks; it is not silently treated as
streaming. Gemma audio may remain a fallback for final-file transcription only
if the user accepts that limitation in writing.

### Measured engine decision

macOS Speech on-device was tested first at the user's direction. It failed the
historical v1 gate at **18.28% clean WER**; its v2 post-hoc 13.86% is not
acceptance because v2 was locked after that run. It is not selected.

whisper.cpp 1.9.5 with two Russian q8_0 fine-tunes was then measured under the
locked v2 gate:

| Model | Clean v2 | Noisy v2 | p95 first partial | Max server RSS |
|---|---:|---:|---:|---:|
| **bond005** (winner) | **3.61%** | 8.33% | 1.110 s | 1.133 GB |
| coriollon (backup) | 6.63% | 4.17% | 1.052 s | 1.138 GB |

Both pass WER/Latency. bond005 has fewer clean errors and better Latin/API
handling, so it wins; coriollon is the backup. Concurrent `gemma4:e4b`
generation measured bond005 at p95 **1.319 s** with 18/18 samples chat-active,
no unload and no chat error.

Raw silence is unsafe: coriollon inserted 10 tokens and bond005 3 on silence.
The capture layer must apply an energy/VAD gate before ASR; the gated harness
produced 0 insertions and did not call ASR. A1.02/A1.03 must implement this and
A1.05 must retest real noise. Full evidence: `docs/a1-whisper-results.md`.

## 3. Core interfaces

Names are conceptual; the implementation must reuse existing ports where they
exist. Core must not import AppKit, SwiftUI, AVFoundation or Speech.

```swift
struct TranscriptEvent: Sendable, Equatable {
    let requestID: UUID
    let segmentID: UUID
    let revision: UInt64
    let isFinal: Bool
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval
}

enum CaptureOwner: Sendable { case dictation, lecture }

enum AudioCaptureState: Sendable, Equatable {
    case idle
    case requestingPermission
    case recording
    case locked
    case finalizing
    case error(CaptureFailure)
}

protocol AudioCapturePort: Sendable {
    func start(owner: CaptureOwner, requestID: UUID) async throws
    func stop(requestID: UUID) async
    func cancel(requestID: UUID) async
    func events() -> AsyncStream<CaptureEvent>
}
```

`AudioCaptureSession` is the only microphone owner. It rejects a second
`start` while any owner is active with a visible conflict; it never stops the
old recording silently. L1 reuses the same session with `owner: .lecture`; it
does not create a second capture service. I1 only observes the published
operation state.

`SpeechRecognizer` is an adapter port in Core terms:

```swift
protocol SpeechRecognizer: Sendable {
    func start(requestID: UUID, locale: Locale) async throws
    func feed(_ frame: AudioFrame) async throws       // 16 kHz mono preferred
    func finish(requestID: UUID) async throws -> String
    func cancel(requestID: UUID) async
}
```

The AppKit adapter converts `AVAudioEngine`/`AVAudioConverter` buffers into
`AudioFrame`; the Speech adapter owns `SFSpeechAudioBufferRecognitionRequest`
and maps its partial results to `TranscriptEvent`.

## 4. State machine and ownership invariants

States: `idle → requestingPermission → recording → (locked) → finalizing →
idle | error`. Permission is requested only after an explicit user gesture.
A denied, revoked, unplugged, interrupted, cancelled or exiting capture stops
the audio engine, cancels the recognition task and closes the temporary
directory. There is no background listening and no automatic restart.

Every start creates a new `requestID`. Every callback (buffer, partial, final,
error, permission, device change) carries that ID. Events with an old ID are
dropped after the session has moved on. A late final never edits another chat,
another request or a newer draft.

The microphone indicator is visible for the whole capture: state, elapsed time
and an accessible label. It is not hidden by the chat, HUD, bubble or (later)
I1 timers. The 5-minute limit uses a monotonic clock. At 4:45 the UI warns; at
5:00 the session stops and finalizes, showing the reason. It does not discard
the transcript silently.

### Failure and conflict rules

| Event | Required result |
|---|---|
| Permission denied/revoked | `error(permissionDenied)`; no retry loop; draft unchanged. |
| Input device unplugged | stop capture, keep already recognized text, show “микрофон отключён”; no auto-resume. |
| Audio interruption / app resigns active | stop capture and finalize what was recognized; show reason. |
| Second owner starts | reject with a visible conflict; the first capture keeps running. |
| App termination | synchronous stop + task cancel + temp cleanup; no audio left behind. |
| ASR backlog above bound | show “распознаю…”, do not grow RAM without limit; stop honestly if the bound is exceeded. |
| Stop / release / lock | stop/finalize only for the matching `requestID`; stale events ignored. |
| Esc / Cancel | discard the current hypothesis, restore the pre-capture draft subject to section 6. |

## 5. Gesture and accessibility

- Press starts capture immediately; a release before 40 pt of upward drag stops
  and finalizes. A click shorter than 250 ms with no speech shows the hint
  “Удерживайте микрофон” and discards the empty capture.
- Drag up 40 pt locks; a visible lock cue and the Stop/Cancel controls appear.
  Release after locking does not stop the capture.
- The mic button is a normal focusable control. Space/Return toggles start/stop
  when focused; VoiceOver exposes “Начать диктовку”, “Зафиксировать”,
  “Остановить” and “Отменить”. No global hotkey is added in A1; existing
  shortcuts must not be repurposed.
- Esc cancels a locked capture. While capture is active, Enter stops/finalizes
  but never submits the chat message.
- State is not conveyed by color alone. Reduce Motion removes the drag
  animation but keeps the 40 pt threshold and the textual state.

## 6. Draft edit policy (fixed before implementation)

At capture start the session stores:

- `baseText` — the exact chat input before dictation;
- `replaceRange` — the current selection in UTF-16 units, or a zero-length
  caret range if there is no selection;
- `chatSessionID` — the conversation that owned the input;
- `requestID` and the draft revision produced by the last voice insertion.

Voice hypotheses replace only `replaceRange + insertedRange`. A partial never
appends a second copy of the same segment. Final text replaces the last partial
for the same `segmentID`, not the whole draft.

Any text change that did not originate from the voice insertion increments the
draft revision and marks `manualEditDetected`. From that moment:

1. live partials no longer overwrite the user's edit;
2. a final transcript is inserted only if the old voice range is still exactly
   the last inserted text; otherwise the final is appended at the current caret
   without deleting the user's text and a visible notice says it was added;
3. Cancel removes only an unchanged voice range and keeps manual edits; if the
   range was edited, Cancel does not rewrite the draft at all.

A late final is applied only when `requestID`, `chatSessionID` and the draft
revision still match. Focus loss, window change, chat switch or a newer request
makes the final non-insertable: it is not pasted into another chat. Enter,
release and finalization never call `send()`.

The transcript is validated against the existing input limit **before**
insertion. If it is too long, the UI shows the limit and keeps the recognized
text in a visible review field with copy/retry; it never inserts a silently
truncated prefix. Temporary dictation audio lives only under an app temporary
directory keyed by `requestID` and is deleted after finalization or cancel; its
path, samples and transcript are not written to audit logs.

## 7. Bounded buffering and chat contention

Audio frames are consumed by one recognition task. The pending queue is capped
by duration and bytes (initial: 30 s / 16 MB). When the recognizer falls behind,
the UI shows “распознаю…”; when the cap is reached the session stops with a
visible notice instead of accumulating unbounded memory. Finished segments are
released; no transcript text is retained in the audio queue.

With macOS Speech, dictation does not use Ollama and therefore does not unload
or contend with the chat model. If a future engine uses Ollama/Gemma, dictation
must have an explicit priority/cancellation rule and must not unload the chat
model silently; that requires a new agreed decision.

## 8. Temporary files and privacy

- No audio is logged, attached to chat history, or copied to user folders.
- The temporary directory is app-owned, unique per `requestID`, and cleaned on
  finalize, cancel, error and termination.
- Audit records only `requestID`, state transitions, durations and an error
  code; never transcript text, audio bytes, device names or secrets.
- A1 does not add network requests. Any cloud ASR is out of scope.

## 9. Acceptance

The criterion → test → source → status matrix is in `docs/a1-acceptance.md`.
The fixed 20-clip synthetic corpus is `tests/fixtures/voice/corpus.json`; the
locked expected text and hashes are in `tests/fixtures/voice/manifest.lock.json`,
generated by `scripts/voice-corpus.py`. Synthetic clips are a regression
fixture, not a substitute for the manual real-microphone checks.

## 10. Open decisions

1. **Engine:** decided 2026-11-12 — bond005 q8_0 selected, coriollon q8_0
   backup, both under the locked v2 metric. A1.03 still has to implement the
   incremental chunk/VAD stream and segment replacement; the model comparison
   only measured phrase-level first partials.
2. **Microphone permission:** Speech recognition is authorized, but the
   microphone is still `notDetermined`; the manual A1.02/A1.05 capture checks
   need the user to grant it in the app.
3. **Shared files:** the user assigned A1 ownership of `ChatInput`,
   `ChatViewModel`, `ApplicationController` and the settings integration points
   on 2026-11-12. Another agent currently has uncommitted D1/C2 changes in
   several of those files; A1 must not fold them into its commits. Core-only
   A1.02 work can start; UI/lifecycle integration waits for that worktree to
   settle or explicit coordination.
