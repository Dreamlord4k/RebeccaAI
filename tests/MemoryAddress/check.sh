#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
CACHE="$ROOT/.build/ModuleCache"
PRODUCTS="$ROOT/.build/swiftpm/out/Products/Release"
OBJECTS="$ROOT/.build/swiftpm/out/Intermediates.noindex/RebeccAI.build/Release/RebeccAICore-t.build/Objects-normal/arm64"
xcrun swiftc -swift-version 6 -module-cache-path "$CACHE" -parse-as-library -I "$PRODUCTS" \
  "$ROOT/tests/MemoryAddress/main.swift" "$OBJECTS"/*.o -o "$ROOT/.build/memory-address-check"
"$ROOT/.build/memory-address-check"
