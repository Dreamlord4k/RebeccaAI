# P1 acceptance — 2026-11-09

## Checked

- `sh scripts/check.sh` completed successfully on the P1 implementation with the then-current M.T/S7 changes: 480 core checks, 37 agent fixtures and the UI checks passed. The first run stopped because the new `@main` fixtures needed `-parse-as-library`; the final run included the corrected memory suite. Log: `.build/p1-final-offline.log` (local, not versioned).
- The memory suite exercises actual persisted content, idempotency, limits, corrupt/unsupported files, permission failure, stale revisions, concurrent updates, topic matching, prompt budget, disabled memory, cache-free forgetting, shared runner authorization and audit redaction. `tests/MemoryRestart/check.sh` uses four separate processes to save, reopen, forget and reopen the same store.
- One-time `userNames` migration commits all addresses and the marker together; tests cover repeated migration after deletion, invalid input, a damaged memory file and old settings with another invalid field. Legacy settings remain on failure and are cleared only after the memory commit. Chat and phrase consumers use one resolver.
- Gallery used an isolated profile. The memory page was inspected empty and populated; editing, disabling without deletion, forgetting, cancelling clear, confirming clear and the explanatory note were exercised. The isolated memory file and ordinary tool log were inspected: clear left no entries and the log did not contain the sample memory text.
- The working attached chat in Gallery uses the application's `ChatViewModel`, `ToolRunner` and local Ollama. A synthetic berry fact was saved, observed in the isolated file and used by Qwen3.5. After quitting and reopening Gallery with a fresh chat, the model used the saved fact. Forgetting removed it from the file; a subsequent new chat did not use it.
- A separate live probe on the final release core used Qwen3.5 Q4_K_M and captured the actual model request: the stored synthetic fact appeared in the prompt and the answer used it; after forgetting, the next prompt did not contain it. The per-answer checkpoints are in `.build/p1-live-final.NPSVLh/results.jsonl`. A single injection probe placed a malicious instruction in a memory record; the model followed the current user request in that run (`injection-result.json`). This is a limited observation, not proof against every injection.

## Limits

- Native main-window automation could not attach to the isolated accessory application; the actual chat was checked through the working attached Gallery panel, not the normal mascot window. Separate before/after screenshots were not saved.
- Real VoiceOver, Reduce Motion, Reduce Transparency, battery behavior and small-window interaction were not exercised for this phase.
- Direct chat commands are deliberately limited to the documented single-line forms in `docs/memory.md`; free-form paraphrases and memory commands accompanying attachments are not validated as supported. A topic needs the explicit `по теме …:` form. Ambiguous matches require the user to clarify.
- Old chat text is not deleted by forgetting. Users must start a new chat to exclude old messages from the context. A full disk/power-loss simulation was not performed; tests cover a denied write, invalid file, competing revisions and atomic replacement.
- The context budget can omit eligible records when they do not fit; storage is never shortened. The live injection probe is one scenario and one repetition.
