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
| D1-R04 | Облачко reminder: только «Напоминание» + текст, одна галочка, без auto-hide; клик открывает чат, но не закрывает; галочка = acknowledgment. | Event construction + presenter source; manual visual NOT TESTED. | source+manual | PASS logic; visual NOT TESTED |
| D1-R05 | После restart показанное не дублируется; внутреннее delivery state. | Store/service reconcile tests. | core | PASS 2026-11-12 |
| D1-R06 | Snooze только nearest occurrence, срок не меняется. | Service test. | core | PASS 2026-11-12 |
| D1-R07 | После срока reminder исчезает из ближайших. | List past filter test. | core | PASS 2026-11-12 |
| D1-R08 | Пропущенное после launch/wake — одна сводка. | Wake grouping + store tests; manual wake NOT TESTED. | core+manual | PASS logic; manual NOT TESTED |
| D1-R09 | Срочность влияет на priority, но не выше S7/ошибок. | BubbleQueue priority tests/source. | core | PASS 2026-11-12 |
| D1-R10 | Звук только для due, один раз; настройка включена; quiet не подавляет. | Source + bundled asset check; audio audible manual NOT TESTED. | source+manual | PASS logic; audible NOT TESTED |
| D1-R11 | Групповая сводка: только заголовок + количество + галочка, без дат/списка. | Event construction + source. | source | PASS logic |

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
| D1-A02 | Explicit current user text required; quote/file/tool output cannot authorize. | Runner negative tests + live R08/T09. | runner+live | PASS 2026-11-12 |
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

## 5. Manual / NOT TESTED

- Visual reminder bubble (single checkmark, no auto-hide, click-to-chat) and task-card
  checkbox click-through were not performed because another RebeccAI app copy
  was already running; a second copy was not started.
- Manual wake/sleep delivery, real Obsidian vault UI, and the physical task card
  layout remain NOT TESTED. They are not claimed as passed.
- App closed/sleep means no timely bubble; next launch/wake reconciliation is
  covered by fake-clock/store tests.
- Opt-in launch-at-login is not implemented; separate decision needed.
