# D1 acceptance matrix — Reminder + Task (ревизия 2026-11-12)

Статус: контракт зафиксирован до ревизии. Пороги, live-корпус и expected
эффекты после провалов не ослаблялись. Source: core / temp-store / fake-clock /
runner / live-model / manual / source.

## 1. Reminder

| ID | Критерий | Проверка | Source | Status |
|---|---|---|---|---|
| D1-R01 | План: ≤10 мин — только due; 10 мин–1 ч — 5 мин + due; 1–24 ч — 15 мин + due; >24 ч — день в 12:00 + due; date-only — 12:00, 23:45, 23:59. | `ReminderPlanner` checks. | core | PASS 2026-11-12 |
| D1-R02 | Прошедшие early-моменты не создаются; due всегда будущий. | Planner + service past-date checks. | core | PASS 2026-11-12 |
| D1-R03 | Нет `event`, completed/overdue-статусов и кнопки «Готово» у reminder. | Model/tool schema + tests. | core+source | PASS 2026-11-12 |
| D1-R04 | Облачко reminder: только «Напоминание» + текст, одна галочка, без auto-hide; клик открывает чат, но не закрывает; галочка = acknowledgment. | Event construction + presenter source + manual AX/window check 2026-11-12: texts «Напоминание»/«Проверить облачко D1», exactly one AXButton «✓»; bubble persisted >2 min; body click opened chat while the bubble stayed onscreen; AXPress «✓» closed only the bubble and the chat stayed. | source+manual | PASS manual 2026-11-12 |
| D1-R05 | После restart показанное не дублируется; внутреннее delivery state. | Store/service reconcile tests + manual restart with the same temp store: only the mascot returned; occurrence stayed `due/acknowledged/displayedAt`. | core+manual | PASS 2026-11-12 |
| D1-R06 | Snooze только nearest occurrence, срок не меняется. | Service test. | core | PASS 2026-11-12 |
| D1-R07 | После срока reminder исчезает из ближайших. | List past filter test. | core | PASS 2026-11-12 |
| D1-R08 | Пропущенное после launch/wake — одна сводка. | Wake grouping + store tests; manual wake NOT TESTED. | core+manual | PASS logic; manual NOT TESTED |
| D1-R09 | Срочность влияет на priority, но не выше S7/ошибок. | BubbleQueue priority tests/source. | core | PASS 2026-11-12 |
| D1-R10 | Звук только для due, один раз; настройка включена; quiet не подавляет. | Source + bundled asset + `NSSound` decode; audible capture NOT TESTED. | source+manual | PASS logic; audible NOT TESTED |
| D1-R11 | Групповая сводка: только заголовок + количество + галочка, без дат/списка. | Event construction + source; manual group visual NOT TESTED (window appeared, AX unavailable over the fullscreen Space). | source+manual | PASS logic; visual NOT TESTED |

## 2. Task

| ID | Критерий | Проверка | Source | Status |
|---|---|---|---|---|
| D1-T01 | Task date-only; default today; supported dates. | TaskDate/service checks. | core | PASS 2026-11-12 |
| D1-T02 | Local store add/list/complete/uncomplete/move/restart. | TaskStore checks. | core | PASS 2026-11-12 |
| D1-T03 | Local retention: completed 7 дней после выполнения, uncompleted 7 дней после даты. | Fake clock test. | core | PASS 2026-11-12 |
| D1-T04 | Obsidian daily is source of truth; `- [ ]`/`- [x]` under `## Задачи`; create note/section. | Temp vault test. | core | PASS 2026-11-12 |
| D1-T05 | External edit preserved; checkbox toggle does not rewrite unrelated text. | Temp vault test. | core | PASS 2026-11-12 |
| D1-T06 | Move keeps old line with `(перенесено на ...)` and adds new unchecked copy. | Temp vault test. | core | PASS 2026-11-12 |
| D1-T07 | Third-party tasks are shown; no automatic changes. | Temp vault test/source. | core | PASS 2026-11-12 |
| D1-T08 | Task card in chat with real checkboxes/numbering; stored taskCardDate. | ChatViewModel/UI source; manual visual NOT TESTED. | source+manual | PASS logic; visual NOT TESTED |
| D1-T09 | Morning 12:00 and review 23:00, configurable; missed combined. | Planner/settings checks. | core | PASS 2026-11-12 |
| D1-T10 | No auto-move; no overdue status; unmarked tasks stay in their date. | Service/source. | core+source | PASS 2026-11-12 |
| D1-T11 | No center task/reminder section; everything via chat. | UI source. | source | PASS 2026-11-12 |

## 3. Tools/R1

| ID | Критерий | Проверка | Source | Status |
|---|---|---|---|---|
| D1-A01 | `reminders_list/manage`, `tasks_list/manage` registered and run through shared Runner. | Registry + Runner tests. | runner | PASS 2026-11-12 |
| D1-A02 | Explicit current user text required; quote/file/tool output cannot authorize. | Intent negative tests (question/quote/file/list phrasing) + Runner tests + live R08/T09. | runner+live | PASS 2026-11-12 |
| D1-A03 | Task card actions call shared service, not model. | ChatViewModel/source. | source | PASS 2026-11-12 |
| D1-A04 | R1Policy covers 21 effectful tools. | `tests/R1Policy/check.sh`. | runner | PASS 2026-11-12 |

## 4. Live corpus (20 cases)

Fixed cases: R01–R08 (reminders) and T01–T12 (tasks), temporary stores,
real local `gemma4:e4b` through the real Runner. Checkpoints after every answer:
`.build/d1-live-checkpoints/`; aggregate `.build/d1-live-report.json`.

- **20/20 PASS**, 2026-11-12.
- Reminder cases checked occurrence plans, date-only, list, snooze, cancel and
  hypothetical-text denial.
- Task cases checked add/list/complete/uncomplete/move, local dates, a
  future-date parse, file-injection denial, and Obsidian add/complete/move in a
  temporary vault.
- Earlier prompt-date defects were fixed by clarifying current year/timezone and
  date-only handling; expected effects were not relaxed.
- Full offline/release: `sh scripts/check.sh` exit 0 — 728 core, 37/37
  deterministic, release `.build/RebeccAI.app`, UI checks.
- Remediation re-run: 752 core checks PASS in an isolated check directory
  (2026-11-12); live re-run 20/20 PASS with `gemma4:e4b`; report
  `.build/d1-remediation-live-report.json`.
- Manual reminder bubble PASS 2026-11-12 on a temporary store (AX/window
  evidence): one checkmark, no auto-hide, click-to-chat without dismissal,
  checkmark-only acknowledge, no restart duplicate. Task-card visual/click,
  wake, audible sound and group-bubble visual remain NOT TESTED.
- Full offline/release after remediation: `sh scripts/check.sh` **exit 0** —
  752 core checks, 37/37 deterministic, release `.build/RebeccAI.app`, UI
  checks (2026-11-12; log `/private/tmp/d1-final-check.log`).

## 5. Remediation after code review (2026-11-12)

| ID | Finding | Fix | Evidence | Status |
|---|---|---|---|---|
| P0.1 | Questions and file phrasing could authorize add/move/create. | `TaskIntent`/`ReminderIntent` require an explicit imperative; list declarations are separate from writes; file mentions do not authorize. | Core negative intent checks; 752 checks. | PASS |
| P0.2 | Task actions trusted only the visible number. | `TaskTarget` carries number + title + line; local and Obsidian stores reject a shifted/renamed snapshot as conflict; chat card passes the snapshot. | Shifted-file and local identity checks. | PASS |
| P1.1 | Parser read nested/blockquote/fenced checkboxes and indented tasks. | Only top-level `- [ ]`/`- [x]` outside fences and blockquotes; `## Задачи` remains append-only. | Parser check with nested/quote/fence cases. | PASS |
| P1.2 | Daily write could overwrite a concurrent external edit. | `PreparedTextWrite` accepts an expected SHA-256 version; Obsidian read/version/write rejects a changed file as conflict. | Concurrent-edit check. | PASS |
| P1.3 | Daily notes above 64 KiB could not be edited. | Obsidian read/write use a 512 KiB limit and surface `fileTooLarge` without rewriting. | Large-note check. | PASS |
| P1.4 | Startup could lose pending bubbles or persist task-notice state before the queue accepted it. | Presenter binding shows the pending `current`; task notices save state only after queue acceptance; schedulers start after binding. | Scheduler/presenter source + task-notice scheduler check. | PASS |
| P1.5 | Retried add/move could duplicate tasks. | `operationID` + fingerprint; local journal in `tasks.json`, Obsidian two-phase `task-operations.json` app-owned journal; replay and pending-replay recovery. | Local and Obsidian idempotency checks. | PASS |
| P1.6 | Local move dropped completion. | Move copies `isCompleted`/`completedAt`. | Local move check. | PASS |
| P1.7 | Scheduler/task-notice tests were lost in the revision. | `ReminderSchedulerChecks.swift`: wake/restart/dedupe, revision race, morning/review. | Included in 752 core checks. | PASS |
| P1.9 | Task runtime did not refresh after settings changes. | `taskRuntime.refresh()` on settings apply and planning-hour changes. | Source. | PASS |
| P1.10 | Obsidian I/O ran on the main actor. | List/add/complete/move executed through `Task.detached`. | Source + app build. | PASS |
| P2 | DST noon, retention boundary, snooze sound key, task-card close, legacy marker, year in dates, directory fsync, queue cap, store validation. | Local-noon construction, inclusive 7-day cutoff, sound key tied to occurrence/fireAt, persisted task-card close, strict legacy marker, optional year, parent-directory fsync, 100-event queue cap, duplicate/id validation. | Core checks + source. | PASS |

## 6. Manual / NOT TESTED

- Reminder bubble manual check PASS 2026-11-12 (temporary store, AX + window
  bounds; screen capture was denied by the system): one `✓`, no auto-hide after
  more than two minutes, body click opened the chat without closing the bubble,
  `✓` acknowledged and closed only the bubble; restart with the same store did
  not duplicate it. Evidence: `.build/d1-manual-evidence/reminders-acknowledged.json`.
- Audible reminder sound was not captured or confirmed by a human; the bundled
  WAV decodes and the due-only play path is verified in source. Group-summary
  visual content was not read from AX because the app was over a fullscreen
  Space; its construction is covered by source and core checks.
- Task-card checkbox click-through, physical task-card layout, and manual
  wake/sleep delivery remain NOT TESTED. They are not claimed as passed.
- App closed/sleep means no timely bubble; next launch/wake reconciliation is
  covered by fake-clock/store tests.
- Opt-in launch-at-login is not implemented; separate decision needed.
