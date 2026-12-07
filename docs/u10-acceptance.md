# U10 — Native acceptance record

Date: 2026-12-06. Frozen authority: design/tokens/rebeccai.tokens.json v8.
Status: native design accepted by user on 2026-12-07. Legacy presentation retired;
v8 is the ordinary launch path. Final full checks and ship passed (`48de618`).
No claim of completed VoiceOver testing.

Native feedback amendment: removed attached model/local footer on the user's
request (2026-12-06); chat now uses 52 + 580 + 88 rows, same 420×720. User
retested microphone and reported it working; no audio backend fix was needed.
The amended native gallery/design checks and release build passed.

Native feedback amendment (2026-12-07): telemetry retains only system CPU,
RAM, GPU and disk; all model/Ollama/thermal/service rows and the entire diagnostics
disclosure are removed, along with their UI-only status/process queries. Borderless
center `performClose` now honors its delegate and hides the window. An AppKit
regression check covers hiding, delegate veto and reopening with the same content;
release build and 80 native PNGs passed. Actual button-click confirmation remains
not separately reported; subsequent explicit design acceptance authorizes retirement.

Subsequent layout feedback (2026-12-07): telemetry is reduced from 320×448 to
320×320, with unchanged metric spacing and fixed footer. Native high-load fixture
includes the reported AX warning to cover wrapping at the smaller height.

## Evidence

- Release build and complete UI suite passed. Last full Core/agent phase ship:
  U10.05 (767 Core checks, 37 deterministic cases, no failures).
- 40 native specimens at 1x/2x (80 PNGs) cover all 25 live reference IDs;
  the five archived V4 boards are excluded. Render via
  `sh scripts/check-u10-gallery.sh` after `sh scripts/build-app.sh`.
- Native PNGs and manifest: `.build/u10/native-current/`. These are generated
  evidence, not committed production assets. Reference exports include shadows;
  comparisons use logical frame dimensions from design/frames.json.
- Fonts: bundled Golos Text and JetBrains Mono; OFL/provenance unchanged.
  CoreText covers Cyrillic/Ё/№/—/°. Missing font/pack fallbacks keep dimensions;
  all four pack and neutral mark states remain distinct without animation.
- Actual-surface text contrast >=4.5:1. Dim roles brighten using existing
  tokens on status/raised surfaces; no change to the frozen palette.
- Independent source review found no Critical defects and three Important
  integration defects. All fixed and rechecked: explicit History navigation,
  voice overlay above growing composer, no selected-model attribution from
  cached inventory. Targeted history/attribution checks and long-draft native
  specimen passed. Review did not perform GUI or physical hardware testing.

## Native coverage

| Reference | State | Current native size | Native exports |
|---|---|---|---|
| `A6IvRb` | stream | 420×720 | 1x / 2x |
| `y7nhE7` | empty | 420×720 | 1x / 2x |
| `X9MVQ` | permission | 420×720 | 1x / 2x |
| `U4LRBZ` | menu | 320×420 | 1x / 2x |
| `mI97e` | offline | 420×720 | 1x / 2x |
| `ZgcHW` | long text | 420×720 | 1x / 2x |
| `MENVz` | unmeasured loading | 420×720 | 1x / 2x |
| `C2tsi2` | reduce motion | 420×720 | 1x / 2x |
| `SO8kw` | thinking mode | 420×720 | 1x / 2x |
| `FZLBG` | normal | 320×320 | 1x / 2x |
| `McfsB` | high load | 320×320 | 1x / 2x |
| `IAjsf` | history + chat | 960×720 | 1x / 2x |
| `djlGn` | recording | 420×720 | 1x / 2x |
| `yvWeZ` | transcribing | 420×720 | 1x / 2x |
| `wRmfz` | Персонаж | 860×620 | 1x / 2x |
| `fHwWA` | Чаты | 860×620 | 1x / 2x |
| `QMUOl` | Память | 860×620 | 1x / 2x |
| `gH6sl` | Модель | 860×860 | 1x / 2x |
| `YDJyS` | Сайты | 860×620 | 1x / 2x |
| `Rzhq6` | Тихий режим | 860×620 | 1x / 2x |
| `A7FdIp` | Obsidian | 860×620 | 1x / 2x |
| `y2mIPn` | Система | 860×620 | 1x / 2x |
| `NbYvy` | Журнал | 860×620 | 1x / 2x |
| `fhtDW` | bubble specimen | 860×430 | 1x / 2x |
| `iaOkk` | format/type specimens | 900×671 | 1x / 2x |

Additional specimens: compact chat/expanded/center; locked and reduced-motion
voice; long voice draft with attachment error; generic marks; unavailable
telemetry; save error; short/long approvals; task/reminder cards; primitives.
These are labelled fixture data and never execute model tools or capture audio.
The normal app uses the existing real service owners and selected settings.

## Known manual limits

- CUA GUI inspection failed with expired node_repl continuation after a long
  wait, including a separate bundle ID. In-process SwiftUI AX inspection only
  exposed the root; it is not evidence that VoiceOver reads the UI correctly.
- User quit the previous instance; preview was launched with `--ui-redesign`.
  User subsequently accepted the design and authorized retirement. Actual
  VoiceOver/IME/physical-display testing is not inferred from that acceptance.
- Physical monitor/Retina switching, real IME and real microphone gestures
  have not been retested in the new UI. Layout policy covers negative origins
  and compact work areas; existing voice/draft/whisper checks pass.
- Actual macOS Reduce Motion/Transparency switches were not changed. The
  reduced voice branch is a fixture; native surfaces are opaque by default.
- Pixel equality is not claimed: AppKit font rasterization and shadow canvases
  differ from Pencil exports. Frozen token colors/sizes and runtime semantics
  take precedence over illustration data and archived boards.
- Legacy paths and dev gates are removed following explicit design acceptance.
  Final full check/release/ship passed; results are recorded below.


## Final acceptance and ship — 2026-12-07

User explicitly accepted the new design and authorized old UI deletion. After
asking what VoiceOver is, the user directed us to continue; a personal VoiceOver
test is outside this acceptance. It is deferred, not passed or silently inferred.
No further manual permission gate blocks the accepted UI rollout.

- `sh scripts/ship.sh --message "refactor(ui): make accepted U10 interface the default" -- <explicit phase paths>`:
  PASS; commit `48de618` pushed to origin/main. The explicit list excluded unrelated
  GeneratedToolRegistry-2 artifacts and config-camera.seb.
- 767 Core checks and 37 deterministic agent cases: PASS, no failed/partial/untested
  agent cases. Capture 48, recognition 21, draft 24 checks: PASS; local whisper
  adapter passes. Complete UI suite and release `.app`: PASS.
- Native gallery runs without redesign flags: 40 specimens / 80 PNGs at 1x/2x,
  all 25 live reference IDs covered; current user-amended rows and sizes pass.
  Handoff hash/token/font/mark check: PASS. Physical Retina/IME behavior remains
  a manual limitation, not a pixel-equality claim.
- Focused read-only retirement review: no Critical/Important findings. Removed
  legacy chat/HUD/control/gallery/approval/bubble branches, old voice status view,
  A/B typography probe and all dev gates. Core/tools/capture owners are unchanged.
- Actual remaining platform limits are listed above; no VoiceOver success claim.
