#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
xcrun swiftc -module-cache-path "$ROOT/.build/ModuleCache" -parse-as-library \
  "$ROOT/Sources/RebeccAICore/Memory/MemoryRecord.swift" \
  "$ROOT/Sources/RebeccAICore/Memory/MemoryStore.swift" \
  "$ROOT/Sources/RebeccAICore/Memory/MemoryService.swift" "$ROOT/tests/MemoryStore/main.swift" \
  -o "$ROOT/.build/memory-store-check"
"$ROOT/.build/memory-store-check"
