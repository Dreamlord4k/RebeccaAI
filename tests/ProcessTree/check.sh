#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
CACHE="$ROOT/.build/ModuleCache"
PRODUCTS="$ROOT/.build/swiftpm/out/Products/Debug"
OBJECTS="$ROOT/.build/swiftpm/out/Intermediates.noindex/RebeccAI.build/Debug/RebeccAICore-t.build/Objects-normal/arm64"
OUT="$ROOT/.build/ui-checks"
mkdir -p "$CACHE" "$OUT"
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" -I "$PRODUCTS" \
  "$ROOT/tests/ProcessTree/main.swift" \
  "$ROOT/Sources/RebeccAI/Adapters/ProcessTreeSampler.swift" \
  "$OBJECTS"/*.o -o "$OUT/processtree"
"$OUT/processtree"
