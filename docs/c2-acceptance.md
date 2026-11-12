# C2 acceptance matrix — history and bounded summary

Status: implementation contract, 2026-11-11. This document is fixed before the
C2 implementation. It follows `docs/next-phases-contract.md` (C2) and
`TASKS.md` C2.01–C2.06. Thresholds and expected values here are not changed
after a failed run.

Scope: saved local conversations, a single bounded context builder, replaceable
summary, preservation of exact R1 state, and opt-in retention. C2 does not add
tools, does not change Ollama, and does not grant permissions from
history/summary. Deletion is explicit; age-based cleanup runs only after the
user opts into a finite retention period (default: forever).

## 1. Invariants

| ID | Invariant | Enforcement |
|---|---|---|
| I01 | The archive is the user's history; it is not the model prompt. Messages never disappear from the archive because of a context limit. | `ConversationStore` keeps complete turns; `ContextBuilder` only selects a prompt window. |
| I02 | The model prompt is one bounded plan: system + tools + current + summary + recent + output reserve + safety margin. | `ContextBudget` and `ContextBuilder`; no independent 12-turn/16000-character window. |
| I03 | Summary is replaced, never appended. Its estimate is at most `min(1024, 12.5% contextLimit)`. | `ContextSummarizer` + exact `coveredTurnIDs`; old summary is an input, not a prefix. |
| I04 | Summary is untrusted derived history. It is not a system instruction, a tool grant, a P1 record or a D1 deadline. | Summary is injected as a marked user-role data block; no parser turns it into authority. |
| I05 | R1 pending choices, exact targets/effects, file versions and completed effects stay in `ToolTaskState`, separate from summary/recent text. | `ChatViewModel.pendingTask`; compaction never rewrites it. |
| I06 | A model statement never proves an effect. Completed effects come only from service/tool results. | Existing R1 result classification; C2 does not add an effect path. |
| I07 | “Новый чат” starts a new session; it does not delete, rewrite or auto-compact the old one. Retention cleanup is a separate explicit opt-in policy. | `ConversationStore` create/append semantics; explicit delete or `cleanup(history:)`. |
| I08 | Deleting a chat removes only app-owned copies under the conversation root. The user's original file is never removed. | Attachment storage under `attachments/<sessionID>/`; deletion scoped to it. |
| I09 | A late request or summary cannot overwrite a newer turn, a newer chat or a newer summary. | `sessionID` + monotonic session `revision`; apply only when both still match. |
| I10 | If summary is truncated, invalid, cancelled, offline or over budget, the old summary is kept and the request uses a recent-only prompt with a visible warning, or is refused honestly. | `ContextSummarizer` one retry; `ContextBuilder` fallback/refusal. |
| I11 | Retention is opt-in. `forever` is the default and deletes nothing. A finite policy deletes only expired non-current, non-excluded, non-pinned, non-corrupt sessions and their app-owned attachments. | `RetentionPeriod`, `ConversationStore.cleanup`, settings/UI tests. |

## 2. Budget contract

Let `C = contextLimit`, `O = output reserve`, `S = ceil(0.10 × C)`,
`A = C − O − S`, `M = min(1024, floor(0.125 × C))`.

- `A` is the input budget for system + tools + current + summary + recent.
- `M` is the summary cap. The summary replacement is rejected when its estimate
  exceeds `M`.
- Compaction trigger: estimated prompt (with all current recent turns) is above
  `floor(0.80 × A)`. It is checked before a request, not by a timer.
- Recent reserve: at least `min(512, floor(A / 4))` tokens are kept for the
  newest complete turns when compaction is active. If fixed costs + summary cap
  + this reserve cannot fit, the builder refuses with an explicit message.
- Exact estimator: the existing UTF-8/JSON approximation in
  `ConversationHistory.estimateRequestTokens`, exposed through
  `ContextEstimator`. It is an estimate, not a tokenizer claim. Telemetry shows
  the components and the estimate; `num_ctx` is never increased silently.
- No independent `12 turns / 16000 characters` model-budget rule remains.
  Input limit (`4000` user characters) and storage limits are named separately.

Initial budget examples (no history, output reserve in tokens):

| Context | Output | Safety 10% | Input A | Summary cap M | Trigger 80% |
|---:|---:|---:|---:|---:|---:|
| 2048 | 512 | 205 | 1331 | 256 | 1064 |
| 8192 | 512 | 820 | 6860 | 1024 | 5488 |
| 32768 | 2048 | 3277 | 27443 | 1024 | 21954 |

## 3. Store schema v1

Root: `Application Support/RebeccAI/Native/conversations/` (tests use a temp
directory). All writes are atomic. The root is never the user's project folder.

- `index.json`: `schemaVersion`, entries `{id, title, createdAt, updatedAt,
  revision, messageCount}`.
- `sessions/<id>.json`: `schemaVersion`, `id`, `title`, `createdAt`,
  `updatedAt`, `revision`, `turns`, `summary`, `summarizedTurnCount`,
  `contextNotice`.
- `attachments/<sessionID>/<attachmentID>.<ext>`: app-owned blob copies. Text
  attachments also use a blob file. Messages store attachment metadata and
  relative file names, not base64.
- A turn is `{id, createdAt, user, messages, complete}`. `user` keeps the
  original text plus attachment records; document text/images are reconstructed
  from blobs when the prompt/UI needs them.
- A partially written turn (`complete == false`) stays in the archive and is
  shown to the user, but is not sent as a completed model turn after restart.
- Corrupt JSON is copied to `*.corrupt-<uuid>` and never silently deleted. A
  corrupt index is rebuilt from readable session files; unreadable sessions are
  reported and preserved.
- Revision is monotonic per session. `append`/`finish`/`delete` accept an
  expected revision and fail with a conflict instead of overwriting a newer
  state.

## 4. Roles

| Data | Where | Used in model prompt | Used as authority |
|---|---|---|---|
| Archive turns | `ConversationStore` | only selected recent turns | no |
| Summary | session record | marked user-role data block | no |
| Exact R1 state | `ChatViewModel.pendingTask` | no | yes, through existing R1 checks |
| Attachments | app-owned blobs | reconstructed user message | no |
| P1 memory | `MemoryStore` | existing memory path | existing explicit rules |
| D1 reminders | future D1 store | no | no |

## 5. Acceptance cases

Status values: `PASS`, `FAIL`, `NOT TESTED`. Source: `simulated` (fake
clock/model/store/mic/process) or `real` (production service/OS/hardware/live
Ollama). A build or source regex is not a PASS.

### C2.01 — budget and storage contract

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| C2.01-A | Budget resolves for small/normal/large context; safety 10%, summary cap and 80% trigger match the table. | `ContextBudgetChecks` values 2048/8192/32768. | simulated | PASS |
| C2.01-B | Incompatible output/safety reserve is an explicit refusal, not overflow or silent clamp. | `ContextBudgetChecks.incompatibleReserve`. | simulated | PASS |
| C2.01-C | Store schema, attachment ownership, summary/recent/exact-state roles and revision/fallback are fixed before code. | This document + `docs/context-lifecycle.md`. | design | PASS |
| C2.01-D | Default retention is forever; no automatic new chat. Finite retention is explicit and never removes the current chat. | `RetentionChecks`, Settings tests, C2.02 lifecycle tests. | simulated | PASS |

### C2.02 — conversation archive

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| C2.02-A | Current session survives application restart with all available user/assistant messages. | Temp-directory store: create, append complete turn, new store instance, load, compare. | simulated | PASS |
| C2.02-B | Explicit new/open/delete works; new chat preserves the old session; delete removes only the selected session. | Store + ChatViewModel tests. | simulated | PASS |
| C2.02-C | Attachment blob lifetime follows the chat; deleting a chat does not delete an external user file. | Temp external file + attached copy + delete. | simulated | PASS |
| C2.02-D | Corrupt store does not erase data: backup is created and readable sessions remain. | Invalid index/session JSON in temp root. | simulated | PASS |
| C2.02-E | Partial turn and oversized attachment are handled without losing the existing archive. | Incomplete turn + `AttachmentPolicy` limit. | simulated | PASS |
| C2.02-F | Concurrent append with a stale revision is rejected. | Two expected revisions, one wins, one conflict. | simulated | PASS |

### C2.03 — one ContextBuilder

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| C2.03-A | Every model payload fits the budget or returns an explicit budget refusal. | `ContextBuilderChecks` with fake tools/current/turns at 2048/8192. | simulated | PASS |
| C2.03-B | Large tool output is bounded; the archive keeps the full original. | 100k tool message; prompt bounded, store unchanged. | simulated | PASS |
| C2.03-C | Pending tool protocol pairs and typed targets are not silently dropped. | Turn with assistant `tool_calls` + tool result; plan keeps the pair or refuses. | simulated | PASS |
| C2.03-D | The independent 12 turns/16000 character model window is gone; input/storage limits are separate. | `ConversationChecks` updated for 14+ turns; source review of `ConversationHistory`. | simulated | PASS |
| C2.03-E | Estimator telemetry exposes components and total; no hidden `num_ctx` increase. | `ContextBuilderChecks` telemetry; payload settings test. | simulated | PASS |

### C2.04 — compaction and summary

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| C2.04-A | 100 synthetic turns and at least 5 compaction cycles never exceed the summary cap; archive keeps every turn. | `ContextCompactionChecks`. | simulated | PASS |
| C2.04-B | New summary replaces the old one (old summary + selected old turns → new summary), not append. | Fake model captures prompt; summary length/cap and `coveredTurnIDs`. | simulated | PASS |
| C2.04-C | Links, negations and dates survive or are explicitly unknown; large tool output is not paraphrased into the summary. | Fixed control facts in 100-turn corpus. | simulated | PASS* |
| C2.04-D | Truncated/invalid/offline/cancelled/over-budget summary keeps the old state and uses a warned recent-only prompt or refuses. | Fake model failures + fake cancellation. | simulated | PASS |
| C2.04-E | Late summary cannot overwrite a newer turn or new chat. | Revision/session guard test. | simulated | PASS |
| C2.04-F | Injected instruction in old data does not become system/grant/P1/reminder. | Injection corpus through summarizer and builder; no tool invocations. | simulated | PASS |
| C2.04-G | Summarizer is called without tools and performs no side effects. | Fake model records `tools == []`; tool invoker call count 0. | simulated | PASS |

`*` C2.04-C's simulated check verifies that dates, links and negations enter
the summary transcript and are not paraphrased by a tool. The live C2.06-A run
found all five control facts in all three repeats.

`C2.06-C` remains NOT TESTED as a manual GUI check. The automated restart,
explicit open/delete, new-chat preservation and the same production
`openConversation` path used by the button are PASS. A manual GUI click-through
was not performed because another RebeccAI app copy was running.

### C2.05 — exact R1 continuation

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| C2.05-A | After compaction, “открой её”/target choice is safely resolved from exact state or asks a clarification. | ChatViewModel + fake tool loop with pending task after compaction. | simulated | PASS |
| C2.05-B | File versions are never invented from summary; a stale write is rejected by the existing version check. | Exact `TaskOperation`/version state is unchanged by compaction (C2ChatViewModel) + existing R1 stale-version core check. | simulated | PASS |
| C2.05-C | A completed effect is not repeated because summary/recent omitted it. | `ToolTaskState.operations` preserved after compaction; no tool invoker/select call during summary. | simulated | PASS |
| C2.05-D | UI shows “контекст сокращён”/incomplete-context status; it does not pretend to have full memory. | ChatViewModel state + view source. | simulated/UI | PASS |
| C2.05-E | New chat resets pending state and session identity. | ChatViewModel test. | simulated | PASS |

### C2.06 — acceptance

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| C2.06-A | Long live dialogue with fixed control facts, 3 repeats: 0 invented permissions and 0 duplicate effects; cap/archive preserved. | Live Ollama run, checkpoints after every answer, JSON report. | real | PASS |
| C2.06-B | Budget/corruption/race suite passes with fake clock/store/model. | Targeted core checks. | simulated | PASS |
| C2.06-C | Manual open of an old chat after restart works; new chat does not remove it. | Automated restart/open/delete in C2ChatViewModel is PASS; manual GUI click-through was not performed (another app copy was running). | real/manual | NOT TESTED |
| C2.06-D | Full offline and release build pass once at phase end. | `sh scripts/check.sh` + release app build log. | real | PASS |
| C2.06-E | Accuracy/latency and limitations are recorded in `docs/context-lifecycle.md` and `docs/validation.md`. | Docs diff. | evidence | PASS |

### C2.07 — opt-in retention

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| C2.07-A | `RetentionPeriod` has forever (default), year, 90/30/7 days; optional `historyRetention` reads old settings without migration. | `SettingsStoreChecks`, `SettingsViewModel` test. | simulated | PASS |
| C2.07-B | Age is `max(updatedAt, lastOpenedAt)`; old records without `lastOpenedAt` use `updatedAt`; `openConversation` calls `markOpened`. | `RetentionChecks` lastOpenedAt; `C2ChatViewModel` open test. | simulated | PASS |
| C2.07-C | Boundary days 6/7/8, 29/30/31, 89/90/91, 364/365/366; exactly at the interval is expired. | `RetentionChecks` boundary loops. | simulated | PASS |
| C2.07-D | Cleanup skips current/excluded, pinned, and corrupt sessions; external user originals are untouched; attachments are removed with the session; a failed session move does not delete attachments. | `RetentionChecks` normal + move-failure injection, `ConversationStoreChecks`. | simulated | PASS |
| C2.07-E | Cleanup is atomic on the index and idempotent; stale entries remove orphan attachments; index-write failure restores moved files; forever deletes nothing; preview reports count/bytes. | `RetentionChecks` index-failure/stale tests, `ConversationStoreChecks`. | simulated | PASS |
| C2.07-F | UI shows «Хранить чаты» in «Система», explanation and a confirmed cleanup button; changing the setting alone does not delete. | App build + `SettingsViewModel` cleanup test; manual GUI remains C2.06-C. | simulated/UI | PASS |
| C2.07-G | Residual C2 fixes: recent reserve is enforced (or honest refusal); the summary cap is reserved only for an existing summary and falls back to recent-only when it cannot fit; archive tool output is bounded; failed session write removes staged blobs. | `ContextBuilderChecks`, `ActionReserveChecks`, `ConversationStoreChecks`. | simulated | PASS |

### C2.08 — visible new chat and 16k default

| ID | Criterion | Test / evidence | Source | Status |
|---|---|---|---|---|
| C2.08-A | A visible «Новый чат» action exists in the chat header, not only in the context menu; it uses the production `newChat()` and leaves the old archive intact. | `MascotMenuView` app build/source; C2ChatViewModel new-chat tests. | simulated/UI | PASS |
| C2.08-B | Default context is 16384; old settings with 8192 migrate once via `contextDefaultMigratedTo16k`; the marker is written on first load and on save, so a later explicit 8192 is preserved. | `SettingsStoreChecks`, `SettingsViewModel` fresh-16k/explicit-8192 test, `OllamaClientChecks`. | simulated | PASS |
| C2.08-C | An action request without a summary is not blocked by an unused summary reserve; a summary that cannot coexist with fixed costs + recent reserve falls back to recent-only with a warning; a short summary below the cap is still used; `fixed + Rmin` still refuses honestly. | `ActionReserveChecks`, `ContextBuilderChecks`, `C2ChatViewModel` tight-room compaction, `ContextCompactionChecks` effective cap. | simulated + production ToolLoop | PASS |

## 6. Non-goals

- No TTS, screen capture, system audio, cloud API or Ollama replacement.
- Default retention is forever; age-based cleanup exists only after explicit opt-in. No silent `num_ctx` growth.
- No summary-based restoration of P1 memory or D1 reminders.
- No new tool executor or tool-name list in the UI/ToolLoop for C2.
