#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
xcrun swiftc -swift-version 6 -module-cache-path "$ROOT/.build/ModuleCache" -parse-as-library \
  "$ROOT/Sources/RebeccAICore/Memory/MemoryRecord.swift" \
  "$ROOT/Sources/RebeccAICore/Memory/MemoryStore.swift" \
  "$ROOT/tests/MemoryRestart/main.swift" -o "$ROOT/.build/memory-restart-check"
RUN_DIR=$(mktemp -d "$ROOT/.build/memory-restart.XXXXXX")
for MODE in save read forget empty; do
  "$ROOT/.build/memory-restart-check" "$MODE" "$RUN_DIR/memory.json"
done
