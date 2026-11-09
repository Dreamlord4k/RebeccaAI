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

## Targeted-проверки

- `RebeccAICoreChecks` — **PASS, 484 core checks** (включая 4 ActionClaim и
  conversation/history attachment tests).
- `tests/ChatViewModel` — PASS: late old request, failed history append,
  canceled attachment operation, per-message override.
- `tests/MemoryAwareModel` — PASS, включая corrupt memory.
- `tests/MemoryStore/check.sh` — PASS (corrupt/unsupported/permission/limits).
- `tests/MemoryAddress`, `tests/MemoryMigration`, `tests/MemoryPrompt`,
  `tests/MemoryRequest` — PASS.
- `swift build --product RebeccAI` — PASS (app build).

## Не проверено

- Полный `sh scripts/check.sh` и `check-ui.sh` не запускались.
- Живой прогон моделей, ручной UI, реальные вложения из Finder/буфера.
- Push/merge/ship не выполнялись.
- `ToolLoop.swift`, `scripts/*`, `tests/AgentEvaluation/*`, `docs/validation.md`,
  `TASKS.md`, `AGENTS.md`, `Package.swift` не изменялись.
