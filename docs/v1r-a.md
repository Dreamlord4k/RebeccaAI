# V1 review fixes — v1r-a

Ветка/worktree: `v1r-a`, база `6194c24` (main). Push/merge/ship не выполнялись.
Полный `sh scripts/check.sh` не запускался по указанию: он общий для второго агента.

## Findings

### 1. ActionClaimPolicy — negation scoped to one action

- Добавлены проверки: утверждение без отрицания → claim; «не создавала» → нет
  claim; «создала, но не открыла» → claim на создание; «не удалось создать» →
  нет claim.
- Политика ищет каждое действие отдельно; отрицание (`не`, `нет`, `не удалось`,
  `не смог` и т.п.) учитывается только в клаузе перед конкретным глаголом.
  «не только» не считается отрицанием.
- Файлы: `ActionClaimPolicy.swift`, `ActionClaimChecks.swift`, `main.swift`.
- Commit: `a9b8963`.

### 2. ChatViewModel — attachment operation identity

- Добавлен `attachmentOperationID`. `addAttachments`/`addAttachment` фиксируют
  identity, а после await проверяют и его, и `sessionID`. `cancelAttachmentProcessing`
  и `newChat` инвалидируют identity.
- Тест с задержанным старым loader: отменить обработку, запустить новую,
  отпустить старую → старые данные не добавляются, busy/error/task нового
  запроса не меняются.
- Для теста добавлен injectable `attachmentLoader`/`attachmentDataLoader`
  (default — прежний `AttachmentProcessor`).
- Commit: `048c556`.

### 3. Memory read degradation

- `MemoryAwareModel` ловит ошибку чтения/бюджета памяти, пишет NSLog и отправляет
  исходные messages без memory block. Chat/stream и action-путь не падают.
- `MemoryService.resolvedAddress` при ошибке чтения логирует и возвращает legacy
  имя; mutations (`remember`/`update`/`forget`/`clear`) по-прежнему пробрасывают
  ошибку.
- Тест: corrupt `memory.json` → chat/stream без memory block; mutation падает;
  файл остаётся байт-в-байт.
- Commit: `312a99b`.

### 4. ConversationHistory — attachment budget

- Размер history turn считает `OllamaMessage.attachmentTokenCost`, а для сообщений
  без него — `AttachmentLimits.imageTokenCost`. Четыре изображения больше не
  занимают 16000 units сами по себе.
- Тест: 4 изображения + текст сохраняются в history и проходят в request
  с context 8192.
- При неудачном `history.append` ChatViewModel очищает `attachments` и
  `lastAttachments`, чтобы вложение не ушло повторно. Тест проверяет, что
  следующий запрос получает пустые attachments.
- Commit: `481736e`.

## Residual findings

### 5. Passive action claims

- Добавлены пассивные формы (`создан/создана/…`, `открыт/открыта/…`,
  `сохранён/…`, `записан/…`, `удалён/…`, `изменён/…`, `заменён/…`,
  `обновлён/…`, `добавлен/…`, `скопирован/…`, `проверен/…`, `выполнен/…`,
  `запущен/…`, `передан/…`, `найден/…`, `вставлен/…`, `переписан/…`,
  `дописан/…`, `поправлен/…`).
- Отрицание работает по клаузе: «Файл не создан», «создан, но не открыт»,
  «не только создан».
- Тесты: `passive creation`, `negated passive creation`, `passive scope`,
  `passive not-only`, `opened/saved`.
- Commit: `39b87b8`.

### 6. Visible memory degradation

- `MemoryAwareModel` сообщает об ошибке чтения через callback; ToolServices
  дедуплицирует предупреждение на запрос (`MemoryWarningBox`), ChatViewModel
  показывает его в существующем `message`/status, не трогая streaming.
- Management уже показывает ошибку через `MemoryManagementModel.error`;
  добавлен corrupt-store тест и проверка, что файл не перезаписан.
- Mutations памяти по-прежнему падают безопасно.
- Commit: `9cff4a0`.

### 7. Cancellation propagation

- `MemoryAwareModel.addingMemory` и `MemoryService.resolvedAddress` сначала
  пробрасывают `CancellationError`, и только потом деградируют/логируют.
- Для теста добавлен `MemorySnapshotProviding` и reader-injection в
  `MemoryService`; `MemoryStore` ему соответствует.
- Тест: отменяемый reader → chat/resolvedAddress бросают `CancellationError`,
  предупреждение не появляется.
- Commit: `ce9adcc`.

## Targeted-проверки

- `RebeccAICoreChecks` — **PASS, 489 core checks** (включая 4 ActionClaim
  active + 5 passive/negation tests и conversation/history attachment tests).
- `tests/ChatViewModel` — PASS: memory warning in chat status, late old request,
  failed history append, canceled attachment operation, per-message override.
- `tests/MemoryAwareModel` — PASS: corrupt memory degrades chat, warning once,
  cancellation propagates, mutations stay safe.
- `tests/MemoryManagement` — PASS: corrupt memory is visible and not rewritten.
- `tests/MemoryStore/check.sh` — PASS.
- `tests/MemoryRestart/check.sh` — PASS (save/read/forget/empty).
- `tests/MemoryAddress`, `tests/MemoryMigration`, `tests/MemoryPrompt` — PASS.
- `python3 scripts/check-agent.py --mode deterministic` — PASS, 37/37; мок
  `CancelChoiceProbe` обновлён под `onMemoryUnavailable` (commit `19750ae`).
- selection probe (`CancelChoiceProbe` + ChatViewModel) — compile/run PASS.
- `swift build --product RebeccAI` — PASS (app build).

### Замечание по standalone-сборкам

`ce9adcc` объявлял `MemorySnapshotProviding` в `MemoryService.swift`, а conformance
`MemoryStore: MemorySnapshotProviding` — в `MemoryStore.swift`. Списки компиляции,
которые берут `MemoryStore.swift` без `MemoryService.swift`, переставали собираться:

- `tests/MemoryRestart/check.sh`;
- `memoryprompt` в `scripts/check-ui.sh`.

Протокол перенесён в `MemoryStore.swift`, поэтому оба списка собираются без правок
скриптов. Повторно проверены `MemoryRestart`, `MemoryStore`, `MemoryAddress`,
`MemoryMigration`, `MemoryPrompt` и полный deterministic. Скрипты `scripts/*` не
изменялись.


## Не проверено

- Полный `sh scripts/check.sh` и `check-ui.sh` не запускались.
- Живой прогон моделей, ручной UI, реальные вложения из Finder/буфера.
- Push/merge/ship не выполнялись.
- `ToolLoop.swift`, `scripts/*`, `tests/AgentEvaluation/*`, `docs/validation.md`,
  `TASKS.md`, `AGENTS.md`, `Package.swift` не изменялись.
