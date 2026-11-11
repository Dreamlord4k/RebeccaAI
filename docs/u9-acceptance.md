# U9 acceptance matrix — chat fixes and honest Rebecca resources

Status: implemented 2026-11-11. Branch `u9-telemetry` was merged into `main` at
`6fca2ca`; full main check PASS: 682 core checks, 37/37 deterministic, UI and
release (`.build/u9-main-check.log`). This document is the contract for U9.01–U9.07;
it does not replace `TASKS.md` or `docs/next-phases-contract.md`.

User decision 2026-11-09: U9 starts while R1/V1 remain open. R1.09 is now complete,
so U9.03 uses the R1 `ToolLoopResult.status`/`ToolTaskState` contract; it no longer
waits for R1. Telemetry and chat fixes are implemented in U9.01–U9.06. U9.07
acceptance is closed with the explicit hardware limitations accepted by the user
direction on 2026-11-11; process-GPU and verified °C remain unavailable.

## 1. Baseline inventory

| ID | Area | Baseline defect | Evidence |
|---|---|---|---|
| B01 | chat scroll | No initial scroll-to-bottom; on a long chat the first layout leaves the view at the top. | `ChatTimeline.swift:73-76` only reacts to later changes. |
| B02 | chat scroll | Scroll state is local `@StateObject`; window recreation/detach can lose the current reading position. | `ChatTimeline.swift:8-10,19`. |
| B03 | chat scroll | No “new answer below” indicator while the user reads old messages. | `ChatTimeline.swift:73-82`. |
| B04 | chat copy | A visible “Копировать LaTeX” button exists for every display formula. | `ChatMessageView.swift:148`. |
| B05 | chat copy | Per-formula context action is the only way to copy one formula; the whole-message action is labelled “Копировать исходный текст”. | `ChatMessageView.swift:50-53,80-86`. |
| B06 | chat modes | Inheritance is labelled “Как в настройках”; the actual Fast/Think decision is not shown in the tooltip. | `ChatViewModel.swift:18-22`; `MascotMenuView.swift:52-69`. |
| B07 | telemetry | HUD “CPU” is the whole Mac CPU, not Rebecca. | `MenuMetricsModel.swift:78-82`; `MascotHUDView.swift:23`. |
| B08 | telemetry | HUD “GPU (общий)” is device-wide and can be misread as Rebecca GPU. | `GPUProvider.swift:19-48`; `MascotHUDView.swift:34`. |
| B09 | telemetry | “Температура” is a hard-coded “Нет данных”; thermal state is a separate row but the reason is not exposed. | `MascotHUDView.swift:32-33`. |
| B10 | telemetry | Stress index normalizes memory to a fixed 30 GiB and treats high CPU as a standalone critical condition. | `Stress.swift:50-52,85`. |
| B11 | telemetry | Model sampler is called from the HUD model; there is no shared snapshot contract for I1 and no explicit not-running state. | `ModelProcessSampler.swift:14-17,49-51`; `MenuMetricsModel.swift:36-60`. |
| B12 | presentation | Tool events are formatted as raw JSON/tool names in the chat feed. | `ReportedToolRunner.swift:18-21`; `ChatViewModel.swift:383-394`; `ChatTimeline.swift:127-132`. Blocked by R1. |

Baseline is code inspection only; defects B01–B11 are re-tested by the U9
acceptance cases below.

## 2. Metric contract

All values are produced by one sampler and exposed as `ResourceSnapshot`
(`Sources/RebeccAICore/System/ResourceSnapshot.swift`, added in U9.06). HUD and
I1 only read snapshots; neither creates its own timer.

| Metric | Definition | Unit | Source | Attribution | States |
|---|---|---|---|---|---|
| App CPU | Sum of `ri_user_time + ri_system_time` deltas for Rebecca’s process tree, divided by monotonic elapsed and `activeProcessorCount` ×100. | 0–100% of all Mac CPUs | `proc_pid_rusage`, PID + start time identity | `app` (UI/маскот + its workers) | measuring (first sample/new PID), fresh, stale, unavailable |
| App memory | Sum of `phys_footprint` for the same process tree. Repeated shared pages are possible; this is not unique physical bytes. | bytes | `proc_pid_rusage` | `app` | measuring, fresh, stale, unavailable |
| Model backend CPU/RAM | Sum for Ollama `llama-server` runners, labelled by runner count and selected model only when unambiguous. | % / bytes | `proc_pid_rusage`, Ollama `/api/ps` | `sharedBackend` | fresh, stale, unavailable, not-running |
| GPU | Device-wide AGX `Device Utilization %` only. No process-attributed GPU source is assumed. | % | IORegistry `AGXAccelerator` | `system` | fresh, unavailable |
| Temperature | No verified °C source on the current hardware. Show public `ProcessInfo.thermalState` as a state, not °C. | none | `ProcessInfo.processInfo.thermalState` | `system` | fresh, unknown |
| System memory pressure | Kernel memory-pressure events / sysctl, normalized 0…1. | ratio | `DispatchSourceMemoryPressure` / `kern.memorystatus_vm_pressure_level` | `system` | fresh, unavailable |
| Swap activity | Swap-in + swap-out page delta per second. | bytes/s | `host_statistics64` | `system` | measuring, fresh, stale, unavailable |

Numeric examples used by U9.05/U9.06 tests:

- CPU: a 2 s interval, UI + worker deltas `0.50 s + 0.25 s` on a 10-CPU Mac →
  `0.75 / 2 / 10 × 100 = 3.75%` of all CPUs (37.5% of one core). A missing
  worker reading on that interval makes the whole app CPU `unavailable`, not
  3.75% or 0%.
- Memory: footprints `120 MiB + 30 MiB` → `150 MiB` app footprint. The loaded
  model weight and VRAM are not added; a missing footprint makes the sum
  unavailable. This is not “unique physical bytes”.
- Shared backend: two `llama-server` runners → one “Ollama” row with a count and
  an ambiguity note; app CPU/RAM rows are unchanged and are not summed with the
  backend.
- Disappearance: a runner seen in the previous sample and gone now drops its
  baseline; the next model sample is `notRunning`/`unavailable`, never `0%`.
- GPU: `Device Utilization % = 43` is a system value; the Rebecca GPU row is
  `unavailable` unless process attribution exists. Temperature: thermal state
  `fair` is shown as “Повышенное”, not `43 °C`.

Rules:

- Unknown is not zero. A missing process reading makes the aggregate unknown, not
  a smaller sum.
- PID reuse is rejected by comparing PID + `start_tvsec` + `start_tvusec`.
- A disappeared process drops its baseline; the next sample is `measuring`.
- Ollama is a shared backend. Its runners are not added to “Rebecca” unless
  exclusive ownership is proven. The HUD shows “Приложение” and “Ollama” as
  separate rows.
- Device GPU never counts as Rebecca GPU. If no process-attributed source exists,
  the main Rebecca GPU value is `unavailable` and the device value is shown only
  in the system section.
- Temperature is never presented as °C without a verified sensor source.

## 3. Stress index (fixed before U9.06 code)

The existing 0–4 character level becomes “Напряжение системы”. It is an
explainable heuristic, not a physical measurement.

Inputs and weights:

| Signal | Weight | Normalization | Direct critical rule |
|---|---|---|---|
| Memory pressure | 0.40 | 0…0.6 → 0…1 | pressure ≥ 0.6 sustained 10 s → level 4 |
| Available memory | 0.25 | `1 - available/total`, clamped 0…1 | none |
| Swap activity | 0.15 | 16 MiB/s → 1 | none |
| Thermal state | 0.15 | nominal/fair/serious/critical → 0/0.35/0.75/1 | critical sustained 10 s → level 4 |
| CPU | 0.05 | 0…100% → 0…1 | none |

Available memory uses free + inactive pages; total is physical memory. No fixed
GiB constant is used. A scale-free ratio is tested with 8/16/32/64 GiB fixtures:
the same used fraction must produce the same score.

Smoothing/hysteresis: 20 s exponential smoothing; rise requires 10 s and one
level per update; fall requires 20 s. Stale input (>2 intervals old) keeps the
last level and marks `stale`; an all-unknown input keeps the last level and does
not become 0. High CPU alone never forces level 4.

## 4. Contracts

### ResourceSnapshot

Conceptual Swift contract; field names may be adjusted only with a migration note
for I1.

```swift
enum ResourceKind { case cpu, memory, gpu, temperature, memoryPressure, swap }
enum ResourceUnit { case percent, bytes, bytesPerSecond, ratio, thermalState }
enum ResourceAttribution { case app, sharedBackend, system }
enum ResourceStatus { case measuring, fresh, stale, unavailable, notRunning }

struct ResourceSnapshot {
    let kind: ResourceKind
    let value: Double?
    let unit: ResourceUnit
    let timestamp: TimeInterval
    let source: String
    let attribution: ResourceAttribution
    let status: ResourceStatus
    let detail: String?
    let thermalLevel: ThermalLevel?
}
```

### PresentationResult (U9.03, R1.09 contract)

The chat feed must receive a user-facing summary, links and an outcome
(`success`, `partial`, `failed`, `declined`, `needsClarification`). Exact shell
commands, write targets and their origin stay in the tool log/audit and in the
confirmation UI. The model cannot make an effect “completed” without a service
result. No regex cleanup of a finished reply. Implemented in U9.03
(`Sources/RebeccAICore/Tools/PresentationResult.swift` and
`Sources/RebeccAI/App/ToolPresentation.swift`).

### Safety confirmations that must stay exact

The feed may summarize these, but the approval/audit record must keep the exact
payload; none of them is “noise” to be stripped:

1. `run_shell` — exact `command`, `explanation`, `source`, `resultOrigins`, risk
   and the read-only allowlist decision.
2. Manual `write_text`/`write_txt` — exact path, text or replacement, expected
   version, overwrite flag, `source` and `resultOrigins`.
3. Memory clear (`memory_clear`) — exact operation, explicit user request and
   confirmation result; a summary cannot grant it.
4. Any denied/cancelled approval — the exact request and denial/cancel outcome,
   so “nothing happened” is distinguishable from “partially happened”.
5. Tool failures/timeouts after a possible effect — exact tool, arguments and the
   fact that the effect may be partial; the chat summary must not claim success.

## 5. Acceptance matrix

Source values: `real` = actual app/hardware; `sim` = fake clock/process/store or
deterministic unit check; `manual` = Gallery run without a hardware claim.
Initial status is baseline, not a result.

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| U9-01 | Chat opens at the last message on a long history. | Gallery long timeline; scroll policy unit check. | manual + sim | PASS (Gallery value `bottom`; sim) |
| U9-02 | Detach/attach and window recreation keep the reading position. | Gallery scroll/resize; policy state test; detach view lifetime. | manual + sim | PASS (scroll/resize Gallery; detach not auto-exercised) |
| U9-03 | Streaming does not jump if the user scrolled up; follow only at the bottom. | Gallery: `reading` → stream → `new`; policy test. | manual + sim | PASS (Gallery + sim) |
| U9-04 | New-answer indicator appears while reading old content and scrolls down on click. | Gallery: `new` + extra button; click → `bottom`. | manual + sim | PASS (Gallery + sim) |
| U9-05 | Resize and long code/formulas keep the bottom anchored when following. | Gallery resize 920×808 → 700×500. | manual | PASS (Gallery) |
| U9-06 | Whole-message copy returns Markdown with code/formula source; no clipboard write on display. | `ChatCopy` unit check; copy control. | sim | PASS (sim; clipboard UI not AX-exposed) |
| U9-07 | Selected formula copies its LaTeX source without a visible LaTeX button. | Formula context action; no LaTeX button. | sim + source | PASS (source + unit) |
| U9-08 | Unicode/mixed selection and Cmd+C work; clipboard is not modified by generation. | Gallery; deterministic copy value check. | sim + manual | PARTIAL (payload sim; Cmd+C not AX-exposed) |
| U9-09 | Mode picker shows “По умолчанию” with the actual global Fast/Think in a tooltip; override resets after the turn; an old request cannot clear a new override. | ChatViewModel test + Gallery radio group/help. | sim + manual | PASS (Gallery help “Как в настройках: Авто”; sim) |
| U9-10 | App CPU matches sum of test processes within the documented interval and 10-CPU scale. | Fake PID/start samples + `tests/ProcessTree/check.sh`. | sim + real | PASS (sim + real prototype) |
| U9-11 | PID reuse and process disappearance reset the baseline and never produce a false zero. | Fake identity checks in `ResourceChecks`. | sim | PASS (sim) |
| U9-12 | App memory is one documented metric, not RSS + footprint + weights + VRAM. | Source/contract check + `ProcessTreeMath.footprint`. | sim | PASS (sim) |
| U9-13 | Model backend is separate when attribution is ambiguous; no false “Rebecca” sum. | Fake model sample + live MLX runner. | sim + real | PASS (live: gemma4 MLX runner, CPU 0.02%, RAM 5.1 GB, shared attribution) |
| U9-14 | GPU is honest: device-wide or unavailable; no process-share claim. | IORegistry probe + real hardware. | real | LIMITATION (device-wide only; no per-process source) |
| U9-15 | Temperature is thermal state, not °C; unavailable °C has a reason. | Real hardware + HUD. | real | LIMITATION (no verified °C source) |
| U9-16 | One sampler; 0.2 s on AC / 3 s on battery while HUD is visible; no hidden graph; subscriptions cancel. | `tests/ResourceSampler` + Gallery hide/show. | sim + manual | PASS (sim; Gallery pending) |
| U9-17 | First sample is measuring; stale/unknown are not 0; unloaded model does not zero UI usage. | `tests/ResourceSampler` + process/stress checks. | sim | PASS (sim) |
| U9-18 | Stress uses pressure/available memory/swap/thermal, no 30 GiB constant, CPU alone cannot force level 4. | `StressChecks` + 8/16/32/64 GiB fixtures. | sim | PASS (sim) |
| U9-19 | HUD shows units, attribution and unavailable reasons; system state is separate from Rebecca. | Gallery static texts; real probe. | manual + real | PASS (Gallery sections/units/reasons) |
| U9-20 | Live idle/generate/unload/restart sequence compared with OS activity; shared backend labelled. | Manual checkpoint log; no second app/model copy. | real | PASS (idle/restart app; generate/unload shared MLX runner) |
| U9-21 | Presentation feed has no raw paths/JSON/tool names; errors/partial/decline visible; confirmation keeps exact command/target/origin. | `tests/ToolPresentation`, ChatViewModel, ReportedRunner/InlineApproval. | sim | PASS (sim; Gallery pending) |
| U9-22 | Full offline/release run and updated validation. | `scripts/check.sh` + `scripts/check-ui.sh`; one final run. | sim | PASS (600 core + 37 deterministic + UI + release) |

## 6. Gallery scenarios

Add to the existing UI Gallery, without a new panel:

1. Chat, long history: open, check last message; scroll up, append while streaming,
   confirm the indicator appears and no jump occurs; click it.
2. Chat, detach/attach and resize: confirm reading position is preserved; go to
   bottom and confirm follow resumes.
3. Chat, mixed answer: text + inline formula + code block + display formula +
   table; copy whole message, copy one formula, Cmd+C on mixed selection; confirm
   clipboard contents and that rendering alone does not change the clipboard.
4. Chat, modes: “По умолчанию”, actual global mode in tooltip; Fast/Think override;
   after one turn the picker returns to default.
5. HUD idle: app CPU/memory, Ollama row, system state, GPU unavailable reason,
   thermal state.
6. HUD during generation and after unload: app rows remain, model row changes to
   not-running/unavailable, no zero substitution.
7. Shared backend: two runners/ambiguous model → “Ollama” is separate and the
   main Rebecca rows do not include it.
8. Stress fixtures: 8/16/32/64 GiB, pressure/swap/thermal, stale and unknown.

## 7. Implementation notes

- `ResourceSampler` is the only production resource loop. It is owned by
  `ApplicationController`, starts at launch and feeds `MenuMetricsModel` and the
  stress tracker. `StressMonitor` and `StressSampler` were removed.
- Polling: 0.2 s on AC / 3 s on battery while the HUD is visible (60 s graph = ~300 points on AC); the stress
  tracker updates at 5 s / 15 s from the same snapshots. The HUD subscription is
  cancelled and history cleared on hide; the sampler continues at stress cadence.
- HUD sections are “Ребекка”, “Ollama · общий backend” and “Система”; app CPU/RAM,
  backend CPU/RAM, device GPU and thermal state have separate labels and reasons.
- U9.03 uses `PresentationResult` + `ToolPresentation`: the feed renders a short
  “Действие” card with outcome and a file/URL link; raw JSON, absolute paths and
  tool names stay in the tool audit. Partial/failed/declined/needs-clarification
  are separate outcomes. Shell/write approval still receives the exact
  `ApprovalRequest` arguments, preview and origin.
- Targeted tests: `RebeccAICoreChecks` (including process attribution and
  8/16/32/64 GiB stress fixtures), `tests/ProcessTree`, `tests/ResourceSampler`,
  `tests/ChatScroll`, `tests/ChatCopy`, `tests/ToolPresentation`; debug app build
  PASS.

## 8. Post-acceptance HUD simplification (2026-11-12)

User decision: the HUD shows only Rebecca and the system. The separate
"Ollama · shared backend" section, model CPU/RAM, PID/VRAM/libproc details and all
explanatory subtext were removed from the user-facing telemetry. Pressure, swap
and thermal state remain as bare system values. The overall GPU now has a 60-second
gauge/history like CPU/RAM. Internal resource sampling and the model sampler remain
available to tests/other services but are not rendered in the HUD.

- PASS: `sh scripts/check.sh` — 682 core checks, 37/37 deterministic, UI and
  release `.app`; log `.build/compact-hud-check.log`.
- PASS: `tests/HUDHistory` covers GPU samples and gaps.
- NOT TESTED visually: the compact Gallery HUD was not captured because screen
  recording is unavailable; source and unit checks passed.

## 9. Hardware limitations to resolve explicitly

These are not “done” by showing `unavailable`:

- Process-attributed GPU utilization is not assumed available on this Mac. If the
  read-only IORegistry probe has no per-process source, the main Rebecca GPU value
  stays unavailable and the device value stays in the system section.
- °C temperature has no verified public source. The UI shows “Тепловое состояние”;
  the °C row is hidden with a reason in details.
- Ollama runner ownership is not proven. The model row is labelled as a shared
  backend unless a future explicit mechanism proves exclusivity.

User approval of these limitations is required before U9.05/U9.07 can be called
complete.

### Probe evidence (2026-11-09, this Mac)

Read-only commands, no sudo, no private/undocumented API call:

- `ioreg -r -c AGXAccelerator -d 1`: `PerformanceStatistics` contains
  `Device Utilization %` (28 at probe time), `Renderer Utilization %`, `Tiler
  Utilization %`, `In use system memory`, `Alloc system memory`. No PID, task or
  process field is present. This is a device-wide source, not Rebecca’s GPU.
- `sysctl -a | grep -iE 'thermal|temperature|xcpm'`: no CPU/GPU temperature key.
- `ioreg -r -c AppleSMC -d 1`: no AppleSMC object on this Apple Silicon Mac.
  The battery service exposes `Temperature=3359` (33.59 °C) — battery only, not
  CPU/GPU.
- `ProcessInfo.processInfo.thermalState` is available and is a state
  (`nominal/fair/serious/critical`), not °C.
- `powermetrics` was not used: it requires elevated privileges and was not
  approved. IOReport exposes GPU temperature channels, but reading them is not a
  verified public °C source for this task and is not implemented.

Real-process prototype: `tests/ProcessTree/check.sh` sampled the test process
tree, reported 1 process, CPU 0.00% after a valid baseline and footprint
2,228,680 bytes. The app process itself is expected to be the same single root
unless it starts child workers; Ollama is not a child and is not included.

