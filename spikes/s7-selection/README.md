# S7 selection spike

Throwaway AppKit prototype for S7.01. It proves which selection-capture paths
exist before any product code is written. **The product does not use the copy
fallback:** review showed that `changeCount`/length/types cannot prove the copy
came from the current selection, and a late Cmd+C could change the clipboard
after a timeout. The shipped app is AX-only; this spike is historical.

## Build and run

```sh
sh build.sh            # .build/S7SelectionSpike.app
sh build-fixture.sh    # test selector (AX + synthetic hotkey)
sh build-clipboard-fixture.sh
```

Run from Terminal so the process inherits Terminal's Accessibility permission:

```sh
S7_SPIKE_LOG="$PWD/.build/spike.log" \
  ./.build/S7SelectionSpike.app/Contents/MacOS/SelectionSpike
```

Or launch the bundle and grant Accessibility to it in
System Settings → Privacy & Security → Accessibility. The spike does not request
or enable permissions itself; the status menu only opens the system prompt.

Default hotkey: **⌥⌘T** (Option+Command+T). A menu bar item `S7` also runs one
capture. Logs contain only source, app id, sizes, timings and SHA-256 of the
captured text — never the text itself.

## Manual check

1. Start the spike and leave focus in another app.
2. Select synthetic text in TextEdit, Safari/Chrome or Preview (PDF with text layer).
3. Press ⌥⌘T. A non-activating panel appears near the cursor.
4. Verify the panel text matches the selection and reports `AX` or `COPY`.
5. For `COPY`, verify the previous clipboard is still intact (`pbpaste` or a
   rich-text app) and that a newer user copy is never overwritten.

Fixtures: `fixtures/english.txt`, `russian.txt`, `injection.txt`, `long.txt`,
`browser.html`, `pdf-fixture.pdf`. `make-long-fixture.sh` and
`make-pdf-fixture.sh` regenerate the large text and PDF.

## Test hooks (never used in production)

- `S7_SPIKE_FORCE_COPY=1` skips AX selected text to exercise copy-fallback.
- `S7_SPIKE_PRECHECK_DELAY_MS=800` widens the focus-recheck window for tests.
- `S7_SPIKE_RESTORE_DELAY_MS=500` widens the restore race window for tests.
- `SelectionFixture <bundleID> <fullText> <selectedText>` fills a text element
  through Accessibility and posts ⌥⌘T. Flags: `--race` injects a user copy,
  `--switch` moves focus to Finder, `--select-all` sends Cmd+A (optionally with
  `--focus-page`, which sends F6 first) before the hotkey, `--combo2` sends
  Ctrl+Option+K instead of ⌥⌘T.
- `SendKeys <text> [--select-all]` types into the focused control of the
  frontmost app (used for settings-form checks).
- `AXSelect <bundleID> <start> <length>` selects a range in the largest AX element
  that accepts `AXSelectedTextRange` (works for Preview PDF text) and prints the
  expected/selected SHA-256.
- `AXDump <bundleID> [--print-selected|--texts|--all|--press <label>|--press-role <role>|--set-text <value>]`
  lists elements and can press/change test controls.
- `ClipboardFixture write|check` creates a rich clipboard (plain text, RTF,
  custom binary type) and prints type/size/SHA-256 fingerprints.

## Verified matrix (prototype)

| App | AX | Copy fallback |
|---|---|---|
| TextEdit | PASS | PASS, clipboard restored |
| Chrome page selection | PASS (`AXWebArea`) | refused: 308 copied vs 303 AX range; buffer restored |
| Preview PDF text layer | PASS | not needed |
| Safari page text | not exposed in AX in this prototype | disabled (no AX range) |
| Finder file selection | no text selection | refused before Cmd+C, buffer untouched |

`⌥⌘T` registration returns `status=0`; a physical key press and Secure Input are
still manual checks.

## Known prototype limits

- The test selector is not a substitute for a physical key press.
- Legacy UTF-16 pasteboard aliases (`public.utf16-external-plain-text`,
  `CorePasteboardFlavorType 0x75743136`) are re-declared but not readable after
  restore; UTF-8/NSString/RTF/custom payloads are restored byte-identically.
- Browser/PDF and Secure Input require manual checks.
