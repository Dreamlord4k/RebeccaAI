#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "$ROOT/.build"
OUT=$(mktemp -d "$ROOT/.build/ci-project-test.XXXXXX")
COMMIT=0123456789abcdef0123456789abcdef01234567

sh "$ROOT/scripts/run-project-note.sh" "$OUT" "$COMMIT"
python3 - "$OUT" "$COMMIT" <<'PY'
import json, sys
from pathlib import Path
root, commit = Path(sys.argv[1]), sys.argv[2]
note = root / 'vault/CI-Note.md'
assert note.is_file() and commit in note.read_text(), 'note missing or wrong commit'
entries = json.loads((root / 'tool-log.json').read_text())
assert len(entries) == 1, entries
assert entries[0]['name'] == 'write_text' and entries[0]['source'] == 'llm', entries
assert entries[0]['outcome'].startswith('success:'), entries
print('PASS: production ToolRunner created and audited the CI note')
PY

BEFORE=$(shasum -a 256 "$OUT/vault/CI-Note.md" | awk '{print $1}')
if "$ROOT/.build/ci-project-note" "$OUT" "$COMMIT" >/dev/null 2>&1; then
  echo 'FAIL: CI note was overwritten' >&2
  exit 1
fi
AFTER=$(shasum -a 256 "$OUT/vault/CI-Note.md" | awk '{print $1}')
test "$BEFORE" = "$AFTER" || { echo 'FAIL: CI note changed after collision' >&2; exit 1; }
echo 'PASS: existing CI note cannot be overwritten'
