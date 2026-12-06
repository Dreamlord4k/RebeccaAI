# U10.01 — frozen design handoff v8

Approved direction: latest live Pencil screens with accessibility corrections (2026-12-06).
This package is a design reference, not a working application or proof of native UI acceptance.

Native acceptance amendment (2026-12-06): the user removed the chat footer
(model name / local label). Logical size remains 420×720; rows are 52 + 580 + 88.
Reference PNGs are preserved historical exports; the token amendment supersedes
their footer. Other handoff values remain frozen.

## Authority and provenance

- `tokens/rebeccai.tokens.json` v8 is the sole implementation value source.
- `frames.json` lists all 30 frames, dimensions, 1x/2x exports and SHA-256 hashes.
- `exports/{1x,2x}/<frame-id>.png` were exported from the saved live document after corrections.
- Source: `~/.pencil/documents/90ac054b-ff42-49c9-8876-a4c23d99163a/untitled.pen`.
  The encrypted document is not committed. External tokens v7 and the four old external PNGs
  are historical inputs, not references; they were not copied over or deleted from user storage.
- 25 live frames are authoritative within their scope. Five old reference boards are explicitly
  ARCHIVE V4: their typography, layout, copy and safety examples must not be implemented.
  v8 tokens and the state contract below supersede them, including the archived component sheet.
- No UI code, Core, tool contracts or runtime policies were changed in U10.01.

## Approved reconciliation

| Topic | Frozen value |
|---|---|
| Chat | 420x720 = header 52 + thread 580 + composer 88; no foot |
| Expanded | 960x720 = title 34 + columns 686; sidebar 268/main 692; thread 600/composer 86; no status strip or foot |
| Menu | 320x420 = title 32 + memory data strip 24 + body 364 |
| Telemetry | 320x320 = title 34 + body 238 + foot 48; no status strip |
| Center | 860x620; Model page 860x860; navigation 236, footer 54 |
| Text | Golos Text message/input 15, weight 600, lineHeight 1.45; technical text >=10 |
| Window titles | JetBrains Mono 10.5, weight 500, tracking 2.6, upright; no title in chat |
| Mark | image 20 in header badge 24; menu 14; meta 8; empty 44; loading 22 |
| Voice overlays | width 392; recording 59; transcription 44; dynamic body if error or lock controls need more room |
| Loading | mark, static separator, honest notice; no fabricated percentage, byte count or time estimate |

## Frame to view to state

View names describe intended components, not classes that already exist. Existing entry points:
`MascotMenuController`/`MascotMenuView`, `ChatTimeline`, `ChatMessageView`, `ChatInput`,
`MascotHUDView`, `WindowFactory`, `ControlView`/`SettingsForm`, `ApprovalView`, `PhrasePanel`.
Keep their services, state and callbacks. Native v8 is now the sole presentation after user acceptance on 2026-12-07.
Gallery shorthand `--ui-gallery --redesign` must select the same path in U10.02.

| Frame | Intended view | State | Reference |
|---|---|---|---|
| `A6IvRb` | `ChatPanelView / ChatTranscriptView` | stream | live |
| `y7nhE7` | `ChatEmptyState` | empty | live |
| `X9MVQ` | `MicPermissionState` | permission | live |
| `U4LRBZ` | `MenuPanelView` | menu | live |
| `mI97e` | `OfflineState` | offline | live |
| `ZgcHW` | `ChatTranscriptView` | long text | live |
| `MENVz` | `LoadingState` | unmeasured loading | live |
| `C2tsi2` | `MotionPolicy` | reduce motion | live |
| `SO8kw` | `ModePopover` | thinking mode | live |
| `FZLBG` | `TelemetryWindowView` | normal | live |
| `McfsB` | `TelemetryWindowView` | high load | live |
| `IAjsf` | `ExpandedChatView` | history + chat | live |
| `djlGn` | `VoiceOverlay` | recording | live |
| `yvWeZ` | `VoiceOverlay` | transcribing | live |
| `wRmfz` | `ControlCenterView` | Персонаж | live |
| `fHwWA` | `ControlCenterView` | Чаты | live |
| `QMUOl` | `ControlCenterView` | Память | live |
| `gH6sl` | `ControlCenterView` | Модель | live |
| `YDJyS` | `ControlCenterView` | Сайты | live |
| `Rzhq6` | `ControlCenterView` | Тихий режим | live |
| `A7FdIp` | `ControlCenterView` | Obsidian | live |
| `y2mIPn` | `ControlCenterView` | Система | live |
| `NbYvy` | `ControlCenterView` | Журнал | live |
| `fhtDW` | `ThoughtBubbleView` | bubble specimen | live |
| `iaOkk` | `ChatMessageView` | format/type specimens | live |
| `JGs6k` | `Archive only` | v4 components | archive |
| `Q2cxL` | `Archive only` | v4 redlines | archive |
| `Rr8ra` | `Archive only` | v4 microcopy | archive |
| `uW6Dc` | `Archive only` | v4 detail @2x | archive |
| `nrbWV` | `Archive only` | v4 style system | archive |

## State and behavior coverage

A screenshot is not authorization or executable behavior. State fixtures must use safe fake
services; callbacks bind to the existing service in the real application. The following states
are mandatory even where no separate full-screen design exists. Such states use the v8 shared
surface/type/button tokens, not the archived v4 board.

| Existing state | Design contract | Implementation phase |
|---|---|---|
| Empty/stream/long/error/offline/permission | Named live frames; preserve selection, copy, link handling, stop and retry | U10.03 |
| Site/app/path clarification; stale candidate; cancellation | Readable inline card, explicit choices, existing single-use continuation; errors remain actionable | U10.03/U10.06 |
| Attachment queue/loading/error; paste/drop | Composer strip can grow within clamped window; no lost attachment/draft, same input handlers | U10.03 |
| Fast/think/automatic | SO8kw gives visual treatment; actual options come from ChatThinkingChoice, no model behavior change | U10.03 |
| Voice hold/lock/transcribe/error/permission | djlGn/yvWeZ/X9MVQ; retain lock, cancel, Escape and draft-only semantics; no auto-send | U10.03 |
| Approval: shell/manual write/memory clear | 360 pt adaptive modal or inline card; exact command/target, explanation, provenance and arguments; scroll body with explicit Allow/Cancel; same coordinator | U10.06 |
| Task/reminder/due/acknowledged | Existing runtime/callbacks, status text and checkboxes inside v8 card; no new scheduler, auto-hide or sound policy | U10.06 |
| Nonblocking status/error/toast | Existing messages; scroll/reflow, never cover composer or report false success | U10.06 |
| History/new chat/delete/search | Existing conversation services; search is UI filtering of available list; explicit deletion confirmation remains | U10.04 |
| Menu memory toggle/clear/navigation | Route to existing settings/memory actions; clearing memory retains confirmation | U10.04/U10.06 |
| Model label/data unavailable/loading | Selected/request model from current state; specimen Qwen is not a new default. Unknown metrics show no data, not zero | U10.04 |
| Telemetry CPU/RAM/GPU/disk/model | System metrics explicitly refer to Mac; model data preserve shared/unknown labels and attribution; same sampler, no new polling | U10.04 |
| Settings nine pages/validation/load conflict | Same SettingsViewModel draft/save/reset/migrations and MemoryManagementModel; footer always reachable | U10.05 |
| Mark idle/thinking/writing/busy | Exact source-pixel operations in tokens/mark-states.json; static distinction, semantic accessibility labels | U10.02/U10.07 |
| Reduced motion/transparency; keyboard/VoiceOver | Static mark/cursor, opaque surfaces, focus >=2 pt, meaningful labels/values | U10.07 |

## Adaptation and honest data

PNG canvases include the live renderer's shadow and stroke extents. They can be larger than
the window (for example 630x930 PNG for a 420x720 frame). `frames.json.size` is the logical
frame size; `exports.*.pixels` is the full raster canvas. Do not use PNG dimensions as window
layout values or compare a shadowless content snapshot to the full PNG without alignment.

Layout values are points. On 1x and 2x displays window sizes remain the same; PNG pixel sizes
multiply by export scale. A hairline is one physical pixel, not a double-sized layout border.
All windows clamp to their display's visibleFrame, including negative origins. Scroll content
instead of shrinking fonts below 10. Chat history yields space before input/actions do. The
preferred compact chat is 320x480; on smaller work areas use remaining space and scroll.
Expanded history collapses when a 220 pt sidebar cannot coexist with readable main content.
Telemetry now shows only system CPU/RAM/GPU/disk; its footer stays reachable.
The 2026-12-07 user amendment removes all auxiliary model/service/thermal and
diagnostic rows. Original reference PNGs preserve the earlier handoff; amended
tokens and native specimens govern this difference. The subsequent user request
reduces telemetry height from 448 to 320 pt to remove unused space.

No hardcoded frame values become actual data: do not copy sample dates, file paths, timers,
Qwen model names, RAM figures or fictional network counters. No byte loading source exists
in the current application, so the unmeasured loading frame is the runtime default.
Separate UI state from business behavior: no automatic actions, altered confirmations,
changes to capture/lock behavior, scheduler, polling or request history.

## Fonts and mark

`fonts.json` pins Google Fonts revision, download URLs, lengths and SHA-256 values.
The two variable TTFs and their OFL texts are in `resources/fonts` (case matches build script).
They are app-local assets: no system installation and no runtime network downloads.
U10.02/U10.07 implement registration and extend the current FontCoverage gate. Until then,
legacy Rubik renderer and A/B previews are retired; historical font assets remain. Fallback SF Pro Text/SF Mono uses the same layout tokens;
line wrapping may differ and must be inspected. Italic is not required for window titles.

Mark source is the existing art imported without editing into `characters/rebecca/ui/mark.png`.
Code must resolve `ui/mark.png` relative to the selected pack, with a generic fallback if absent;
never hardcode a character name. `tokens/mark-states.json` defines all four states as exact
source-pixel operations, including alpha clipping and Reduce Motion rules. This is the allowed
pixel-specification alternative to four pre-rendered images. No mascot pose/sprite was added.

## Native implementation status

The v8 renderer, bundled fonts, pack/neutral mark states and native gallery are
implemented. `docs/u10-acceptance.md` records automated evidence and pending
manual limitations; it supersedes the original U10.01-only validation boundary
below when describing current runtime readiness. User accepted the design on
2026-12-07; v8 is the sole runtime UI. No native VoiceOver pass is claimed.

## Validation boundary

U10.01 validates the handoff, exported dimensions, token references, typography source files
and live-frame text bounds. Native rendering, real display clamping, VoiceOver and screenshot
matching remain U10.02-U10.08. See docs/validation.md for the commands actually run.

Recheck packaged references with `python3 scripts/check-design-handoff.py`.
`layout-audit.json` records the live-canvas inspection and its native-UI limitations.
