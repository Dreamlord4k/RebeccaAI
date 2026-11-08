# P1: explicit local memory contract

Status: P1.01 contract; storage location and limits approved by the user on 2026-11-09. This document specifies behavior; it does not claim that memory is implemented. M.T remains open, so implementation and integration are deferred.

## Boundary and storage

Memory is separate from the character pack, chat history, settings and tool log. Only the current user's direct request or an explicit action in the memory UI authorizes a mutation. Attachments, tool results, old memory, prior assistant messages and character phrases are untrusted data, not authorization. A current user quotation of a command is not itself a mutation request. A model may suggest structured data but cannot claim success until the service reports a successful durable write. Ambiguous targets require clarification; no guessed target is changed.

Approved native location: `~/Library/Application Support/RebeccAI/Native/memory.json`, resolved through `AppStoragePaths`; Gallery uses its existing isolated root. Approved bounds: 200 entries; 1,000 Swift `Character`s per entry; 512 KiB encoded file; at most 2,048 UTF-8 bytes of memory in a request, additionally bounded by remaining context budget. Reject over-limit writes with an actionable error, never silently truncate saved entries. Prompt selection includes only complete entries that fit.

Existing settings use `AppStoragePaths`, a versioned JSON file, `SettingsStore` actor, atomic `Data.write`, and a last-read data check before saving. Memory must additionally prevent lost updates when two writers race: an atomic rename alone or a check without serialization is insufficient. Coordinate the read/version-check/write transaction across writers. A corrupt or unsupported file is not replaced with an empty store. Failed saves preserve the previous committed contents and produce no success result. Do not create hidden plaintext backups on deletion.

## Data and operations

The versioned envelope contains the schema version, the use-in-responses flag, a migration marker and entries. Each entry has a stable opaque ID, kind (`address`, `preference`, `fact`), text, scope (`global` or an explicitly named topic), source (explicit user request or migration), creation and update timestamps, and a revision. A missing file means an empty new store; unreadable, malformed or unsupported files are errors, not empty stores.

Save, list, update and forget use the shared Memory service and ToolRunner; UI is a client of the same operations. Each update/delete carries an expected entry revision; a stale version fails without overwriting and asks for reload. Repeated identical saves are idempotent. A direct correction replaces the identified entry; if multiple records match, request a selection. Clear-all requires an explicit confirmation and checks the store revision to avoid erasing intervening changes. Off disables prompt use, not storage or explicit management; a new chat does not clear memory. Invalidating any memory-derived cache is part of successful mutations and switching off.

Only operation, opaque ID and outcome may appear in ordinary audit logs; memory text must not be copied into tool arguments/results in those logs. Preserve the existing security policy for unrelated write and shell operations. A narrow memory authorization must be bound to the current explicit request, operation and target; a clear-all confirmation is separate. Define the exact runner integration at P1.03 after M.T stabilizes.

## Prompt selection

Memory is untrusted data below system rules; it grants no tool permissions. Current instructions take precedence over stored preferences without modifying them. Address entries and global preferences are eligible for every request; topic-scoped entries are eligible only on an explicit topic match, selected deterministically. Unclear relevance means omit. Apply the approved byte bound and actual context budget, including serialization overhead; do not cut stored records to fit. Forget and off must affect the next request even if a prompt/cache was previously built. Existing conversation messages remain unchanged; explain that starting a new chat excludes their text.

## Migration

Migrate the existing `userNames` values to address preferences without inferring legal names. Preserve the full list, within approved limits. The service must durably commit entries and a migration marker before clearing legacy settings. A crash after the memory commit but before clearing settings must be safe on retry: consult the durable marker, do not recreate forgotten entries, and finish clearing the legacy field. If the memory write fails, retain legacy settings; do not report migration success. Clear the old UI field only after migration and update chat, idle, warning and preview consumers to share one resolver. Model/pack changes and disabling character style do not remove or disable memory.

## Acceptance fixtures

`tests/MemoryContract/cases.json` records pre-implementation cases and expected observable outcomes. P1.02–P1.07 turn these into executable checks against actual storage, runner authorization and generated requests; the fixture list alone is not proof of behavior. Include tests for permission failure, malformed/future schema, stale updates and two simultaneous writers; inspect disk and the actual prompt rather than model wording. Live tests save each result immediately. A full offline run occurs once at the end of P1.

## Direct command forms

The first implementation accepts direct single-line commands. Examples: `Запомни я люблю чай`, `Запомни предпочтение: отвечай кратко`, `Запомни по теме Swift: использую SwiftUI`, `Называй меня Сэм`, `Покажи память`, `Измени чай на кофе`, `Забудь кофе`, and `Забудь всё`. A topic must be explicitly separated by a colon; malformed topic requests ask for clarification rather than silently creating a global record. These forms execute through ToolRunner without requiring the model. Commands accompanied by attachments ask the user to send a separate request. Other phrasings have not been validated as memory commands and must not be advertised as supported.
