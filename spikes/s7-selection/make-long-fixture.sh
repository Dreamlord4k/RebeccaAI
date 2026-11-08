#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
python3 - "$ROOT/fixtures/long.txt" <<'PY'
import sys
unit = "Long selection fixture with 42 numbers, https://example.com/x?q=1 and code x = 7. "
text = (unit * 120).strip()
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    handle.write(text + "\n")
print(len(text))
PY
