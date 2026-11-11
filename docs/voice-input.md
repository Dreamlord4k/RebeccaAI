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
| macOS Speech (`SFSpeechRecognizer`) | `ru-RU` is supported; `supportsOnDeviceRecognition == true`; speech and microphone authorization are both `notDetermined`. | Read-only probe of `supportedLocales()` and authorization status; no prompt was shown. | Best no-download streaming candidate; requires user permission. |
| whisper.cpp | Not installed (`whisper-cli`, `whisper-cpp`, `whisper` absent); no Russian model present. | `which` and `/opt/homebrew/bin` inspection. | Requires install + model download approval. |

Measured cold start, WER, first-partial latency and RAM are **not** claimed yet.
The 1.76 s / 0.65 s figures are warm file-transcription times, not the A1
`p95 first partial <= 2 s` gate.

### Why Gemma audio is not the A1 streaming engine

The contract says that a backend which works only on a completed file is not a
PASS for streaming dictation. Chunking a file into 1–2 s windows would be a new
spike with boundary duplication and loss risks; it is not silently treated as
streaming. Gemma audio may remain a fallback for final-file transcription only
if the user accepts that limitation in writing.

### Recommended engine decision

Use **macOS Speech on-device** (`SFSpeechRecognizer` with
`requiresOnDeviceRecognition = true`, `ru-RU`) for A1. It is already present on
the Mac, needs no model download, provides partial hypotheses and can be
cancelled. Risks to measure before acceptance: on-device quality, first-partial
latency, behavior while the chat model is generating, and permission/device
changes. If the gate fails, the fallback is a separately approved whisper.cpp
install, not a silent switch.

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

## 10. Open decisions (blocking A1.01)

1. **Engine:** approve macOS Speech on-device `ru-RU` (recommended, no download)
   or approve a local whisper.cpp install/model download. Without this, A1.01
   cannot meet “выбран движок по контракту”, and A1.02–A1.05 must not be
   presented as accepted.
2. **Shared files:** A1 needs the chat input, chat view model, app lifecycle and
   settings integration points. Another agent is currently changing D1 files in
   the same worktree; the owner of `ChatViewModel`, `ChatInput`, lifecycle and
   settings must be agreed before integration. Design/fixtures are safe;
   editing those shared files in parallel is not.
