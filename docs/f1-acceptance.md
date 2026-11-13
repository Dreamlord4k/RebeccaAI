# F1 acceptance matrix — ambient facts (2026-11-13)

Статус: контракт зафиксирован до реализации. Пороги, интервалы и expected
поведение после провалов не ослаблялись. Source: core / fake-clock / temp-file /
source / manual / live-app.

## 1. Content

| ID | Критерий | Проверка | Source | Status |
|---|---|---|---|---|
| F1-C01 | В паке персонажа ≥30 коротких фактов; у каждого ID, текст, источник, дата проверки, тема. | `AmbientFactCatalog` validation + `characters/rebecca/facts.json`. | core+source | PASS 2026-11-13 |
| F1-C02 | Источники проверены; нет новостей, медицинских советов, длинных цитат и утверждений о пользователе. | `docs/ambient-facts.md` + review. | source | PASS 2026-11-13 |
| F1-C03 | Стиль/вступление только в `characters/<id>/phrases.json`; Core не знает имени персонажа. | Loader + `PhraseSelector` checks; grep Core for character name. | core+source | PASS 2026-11-13 |
| F1-C04 | Набор загружается из пака; отсутствие facts.json не ломает другой пак. | Temporary pack checks. | core | PASS 2026-11-13 |

## 2. Scheduling

| ID | Критерий | Проверка | Source | Status |
|---|---|---|---|---|
| F1-S01 | Liveliness 0 — факты выключены; 1/2/3/4 — базовые интервалы 90/60/40/25 минут. | Fake clock over 24 h for all levels. | core | PASS 2026-11-13 |
| F1-S02 | Jitter ограничен и не выходит за 0.9–1.1 базового интервала. | 100 deterministic intervals. | core | PASS 2026-11-13 |
| F1-S03 | Recent IDs: последние 20 не повторяются; показанные ID не повторяются; при исчерпании кандидатов — молчание. | Fake clock + synthetic catalog. | core | PASS 2026-11-13 |
| F1-S04 | После sleep/wake нет накопленной очереди: wake сдвигает следующий срок, а не показывает пропущенные. | Fake clock + explicit `didWake`. | core | PASS 2026-11-13 |
| F1-S05 | quiet / ввод / ответ модели / A1-capture / pending reminder подавляют показ; факт не копится в очереди. | Policy checks with suppression flags + BubbleQueue checks. | core | PASS 2026-11-13 |
| F1-S06 | Основной режим не запускает LLM, сеть, tools, P1/D1 записи и не выдаёт прав. | Dependency/source review + core checks. | source | PASS 2026-11-13 |
| F1-S07 | Настройка «Интересные факты» включена по умолчанию, отключается пользователем; старые settings читаются. | Settings migration/validation checks. | core | PASS 2026-11-13 |

## 3. Bubble and chat

| ID | Критерий | Проверка | Source | Status |
|---|---|---|---|---|
| F1-B01 | Факт идёт через существующий `BubbleQueue` как `.fact`; reminder/translation/result/error его вытесняют, S7 не теряется. | BubbleQueue tests + presenter source. | core+source | PASS 2026-11-13 |
| F1-B02 | Короткий факт в облачке, источник в detail; hover останавливает auto-dismiss; geometry не перекрывает чат/меню. | `SpeechBubbleTimer` checks + manual window check. | core+manual | PASS core 2026-11-13; manual NOT TESTED |
| F1-B03 | Клик открывает текущий чат с полным текстом и источником ровно один раз. | `AmbientFactChatLog` checks + manual click. | core+manual | PASS core 2026-11-13; manual NOT TESTED |
| F1-B04 | Повторный клик не создаёт вторую строку и не отправляет скрытый запрос модели. | Chat log idempotency check + viewmodel source review. | core+source | PASS 2026-11-13 |
| F1-B05 | Факт не исчезает бесследно при сворачивании: остаётся compact badge до acknowledge/dismiss по существующей политике. | Presenter/source review + manual. | source+manual | PASS source; manual NOT TESTED |
| F1-B06 | Quiet удаляет уже показанный/ожидающий факт, но не reminder и не S7. | BubbleQueue + presenter source/manual. | core+manual | PASS core/source; manual NOT TESTED |

## 4. Acceptance

| ID | Критерий | Проверка | Source | Status |
|---|---|---|---|---|
| F1-A01 | Релевантные core/UI проверки PASS; полный offline/release один раз в конце. | `sh scripts/check.sh`; logs saved. | core+app | PASS 2026-11-13 |
| F1-A02 | Реальный показ факта, hover, клик в чат и отсутствие расходов LLM. | Manual app run with temporary settings/history; observe no Ollama request. | manual | NOT TESTED — another RebeccAI copy is running |
| F1-A03 | quiet/liveliness/battery не ломают показ и не включают развлечение в quiet. | Fake clock + manual/quiet checks. | core+manual | PASS fake clock; battery/manual NOT TESTED |
| F1-A04 | Документы `docs/ambient-facts.md`, `docs/validation.md`, TASKS/DECISIONS обновлены по фактам. | Review. | docs | PASS 2026-11-13 |

## Manual check (NOT TESTED 2026-11-13)

Остановить уже запущенную копию `RebeccAI.app` и запустить одну новую с
временным хранилищем и коротким интервалом только для проверки:

```sh
REBECCAI_GALLERY_DIR=/private/tmp/rebeccai-f1-manual \
REBECCAI_FACT_SECONDS=5 \
.build/RebeccAI.app/Contents/MacOS/RebeccAI
```

Проверить: облачко «Факт» с источником; наведение мыши останавливает
15-секундный таймер; клик открывает чат и добавляет ровно одну строку «Факт»
с полным текстом, URL и датой; повторный клик не добавляет вторую строку;
в истории модели/архиве нового хода нет; при `Живость 0`, quiet, наборе
текста в поле и при активном напоминании новый факт не появляется; после
сна факт не появляется сразу. Скриншот/лог — в `.build/f1-manual-evidence/`.

## Boundaries

- Не новый scheduler: используется `BubbleQueue` D1 и один timer в app adapter.
- Не новый tool и не отдельный UI-исполнитель; факты не вызывают действий.
- L1 ещё не реализован: подавление будущей lecture-записи подключается к тому же
  activity-флагу, когда L1 появится. В F1 проверяется существующий A1 capture.
- LLM-перефразирование не входит в первую версию и не включается без отдельного
  согласования.
