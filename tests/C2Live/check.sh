#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
CACHE="$ROOT/.build/ModuleCache"
PRODUCTS="$ROOT/.build/swiftpm/out/Products/Release"
OBJECTS="$ROOT/.build/swiftpm/out/Intermediates.noindex/RebeccAI.build/Release/RebeccAICore-t.build/Objects-normal/arm64"
OUT="$ROOT/.build/c2-live"
mkdir -p "$OUT" "$CACHE"
export CLANG_MODULE_CACHE_PATH="$CACHE"
export SWIFT_MODULE_CACHE_PATH="$CACHE"
sh "$ROOT/scripts/build-app.sh"
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" -I "$PRODUCTS" \
    "$ROOT/tests/C2Live/main.swift" "$OBJECTS"/*.o -o "$OUT/c2-live"
REBECCAI_C2_REPORT="${REBECCAI_C2_REPORT:-$ROOT/.build/c2-live-report.json}" \
REBECCAI_C2_CHECKPOINT_DIR="${REBECCAI_C2_CHECKPOINT_DIR:-$ROOT/.build/c2-live-checkpoints}" \
    "$OUT/c2-live"
