#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
CACHE="$ROOT/.build/ModuleCache"
mkdir -p "$CACHE" "$ROOT/.build/ui-checks"
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" \
  "$ROOT/Sources/RebeccAI/Views/ChatScrollPolicy.swift" \
  "$ROOT/tests/ChatScroll/ChatScrollChecks.swift" \
  -o "$ROOT/.build/ui-checks/chatscroll"
"$ROOT/.build/ui-checks/chatscroll"
