#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
OUT="$ROOT/.build/a1-draft-checks"
xcrun swiftc -O -parse-as-library \
  "$ROOT/Sources/RebeccAICore/Voice/VoiceDraftSession.swift" \
  "$ROOT/tests/A1VoiceDraft/main.swift" \
  -o "$OUT"
"$OUT"
