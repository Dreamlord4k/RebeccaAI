#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CACHE="$ROOT/.build/ModuleCache"
PRODUCTS="$ROOT/.build/swiftpm/out/Products/Debug"
mkdir -p "$CACHE" "$ROOT/.build/swiftpm-cache" "$ROOT/.build/swiftpm-config" "$ROOT/.build/swiftpm-security"
export CLANG_MODULE_CACHE_PATH="$CACHE"
export SWIFT_MODULE_CACHE_PATH="$CACHE"
xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox \
  -c debug --product RebeccAICore >/dev/null
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" -I "$PRODUCTS" \
  "$ROOT/tests/CIProjectNote/main.swift" "$PRODUCTS/libRebeccAICore.a" \
  -o "$ROOT/.build/ci-project-note"
cd "$ROOT"
"$ROOT/.build/ci-project-note" "$@"
