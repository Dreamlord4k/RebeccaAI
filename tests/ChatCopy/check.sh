#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
CACHE="$ROOT/.build/ModuleCache"
mkdir -p "$CACHE" "$ROOT/.build/ui-checks"
xcrun swiftc -module-cache-path "$CACHE" \
  "$ROOT/Sources/RebeccAI/Views/ChatCopy.swift" \
  "$ROOT/tests/ChatCopy/main.swift" \
  -o "$ROOT/.build/ui-checks/chatcopy"
"$ROOT/.build/ui-checks/chatcopy"
