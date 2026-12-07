# U10 implementation plan

**Goal:** Implement the complete frozen v8 native interface, preserving all existing services.
**Spec:** `design/README.md`, `design/tokens/rebeccai.tokens.json`, `TASKS.md` U10.02–08.
**Execution:** Inline in this checkout, sequential phases; user authorized all U10 on 2026-12-06.
**Architecture:** Token-backed SwiftUI presentation and AppKit window layout; existing view models,
ToolRunner, authorization, storage, sampling and microphone services remain the execution owners.

## Global constraints

- No Core/tool/schema/memory/reminder/capture behavior changes or new dependencies.
- User accepted native v8 on 2026-12-07; it is now the sole UI. Gallery uses `--ui-gallery`.
- Tokens govern values; optional `ui/mark.png` is resolved from the selected character pack.
- Chat 420×720, expanded 960×720, menu 320×420, telemetry 320×320, center 860×620/860.
- Minimum text 10, body/input 15; honest unknown metrics and loading; no spinner/presence copy.
- Clamp to visibleFrame, preserve drafts/attachments/voice; use existing callbacks for actions.
- Keep unrelated GeneratedToolRegistry-2 artifacts untouched. Ship explicit paths only.

## Review focus

- Small/negative-origin displays: composer, approval buttons and settings footer remain reachable.
- Inactive app and reattachment: input selection/IME/voice draft survive layout changes.
- Error/unknown/shared process attribution: no fake zeros, success, loading percentages or model names.
- Approval/cancel and stale target: same coordinator and single-use continuation; no accidental send.
- New pack/missing mark/font and reduced accessibility effects: readable fallback and static state.

## Task 1 — U10.02: token foundation and primitives

Files: new `Views/Redesign/{DesignTokens,DesignPrimitives,PixelMark,ComponentGallery}.swift`;
modify InterfaceTheme/Typography, Gallery, build resources and targeted UI checks.
Produces: `DesignTokens.current`, token color/font/layout helpers (dev gate retired at acceptance),
PanelSurface/Hairline/BubbleShape/TokenButtonStyle/PixelMark and component fixtures.

- [x] Add failing native checks for token decoding/version, v8 palette independence,
  font families, mark state distinction and component rendering at 1x/2x.
- [x] Implement resource-backed tokens, registration, primitives and gated component gallery.
- [x] Verify `sh tests/U10Design/check.sh`, font coverage and release build; review PNGs.
- [x] Update TASKS/validation and ship U10.02 with explicit files and full checks.

## Task 2 — U10.03: attached chat

Files: new Redesign chat/header/composer/thread views; adapt ChatTimeline/Message/Input,
MascotMenuController and attachment layout without changing ChatViewModel behavior.
Consumes: Task 1 tokens/primitives. Produces 420 chat and static state fixtures.

- [x] Cover compact placement and draft/attachment/approval state persistence using existing tests.
- [x] Implement header 52, thread flex, composer 88; без foot and all live states.
- [x] Preserve IME, clipboard, text selection, stop/retry, tool results and voice hold/lock.
- [x] Render empty/stream/long/error/offline/permission/voice and verify bounds; manual VoiceOver is explicitly deferred.
- [x] Update validation and ship U10.03.

## Task 3 — U10.04: menu, telemetry and expanded

Files: Redesign menu/telemetry/history views; MascotMenuController and layout policy.
Consumes existing services/model sampling/conversation callbacks, not a second polling loop.

- [x] Cover display clamping/obstacle placement and unknown/shared telemetry.
- [x] Implement 320 menu, 320×320 telemetry and 960 expanded with 268 sidebar.
- [x] Wire history filtering/new/delete and model/settings/memory navigation; preserve confirmations.
- [x] Render normal/high/unknown data, expanded and compact sidebar; layout checks and user design acceptance recorded.
- [x] Update validation and ship U10.04.

## Task 4 — U10.05: control center

Files: Redesign control chrome/forms, ControlView/Navigation and WindowFactory.
Consumes unchanged SettingsViewModel, memory model, conversation view callbacks.

- [x] Verify all nine pages retain bindings and validation; cover small-height footer reachability.
- [x] Implement 236 navigation, title 34, footer 54; model page 860×860 and scrolling fallback.
- [x] Verify save/reset/read-only/conflict model checks and all page fixtures; manual VoiceOver is deferred.
- [x] Update validation and ship U10.05.

## Task 5 — U10.06: approvals/cards/toasts

Files: Redesign approval/cards/status and existing presentation entry points.
Consumes original ApprovalCoordinator/task/reminder services; returns original callbacks.

- [x] Preserve inline/modal origin/exact command, allow once, decline/close cancellation tests.
- [x] Apply v8 modal/card tokens, scrolling long arguments and reachable explicit actions.
- [x] Render errors, task/reminder and transient status without covering composer.
- [x] Update validation and commit U10.06; final full-phase ship is U10.08.

## Task 6 — U10.07: accessibility and font/mark acceptance

Files: InterfaceAccessibility/Typography, Redesign semantic labels/focus, FontCoverage.

- [x] Verify Cyrillic/Ё/№/—/° and weights without fallback, contrast over real surfaces.
- [x] Implement meaningful VoiceOver labels/values and keyboard focus/actions.
- [x] Verify all four mark states are static under Reduce Motion and opaque surfaces under Reduce Transparency.
- [x] Record native inspection limits and keyboard checks; user proceeded without a personal VoiceOver test, tracked separately without a PASS claim.
- [x] Update validation and commit U10.07; final full-phase ship is U10.08.

## Task 7 — U10.08: visual acceptance and cleanup

Files: native gallery snapshot harness/report and obsolete UI paths only after acceptance.

- [x] Export all live native state fixtures at 1x/2x; verify bounds/tokens, review native specimens and record explicit user amendments/acceptance.
- [x] Fix reviewed differences; verify compact/long/state/approval/voice fixtures and invariants.
- [x] Complete fresh review of UI integration and resolve important findings.
- [x] Remove old presentation paths and dev-only gating after visual acceptance; retain real services.
- [x] Full check/release app and final UI verification; manual limits documented.
- [x] Ship final phase (`48de618`), audit requirements and record actual evidence.

Deferred follow-up: manual VoiceOver/IME/physical-display testing remains unverified;
this is not represented as a successful accessibility interaction test.
