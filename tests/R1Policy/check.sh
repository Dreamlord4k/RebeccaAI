#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "$ROOT/.build/ModuleCache" "$ROOT/.build/swiftpm-cache" "$ROOT/.build/swiftpm-config" "$ROOT/.build/swiftpm-security"
export CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache" SWIFT_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox -c debug --product RebeccAICoreChecks
BIN=$(xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox -c debug --show-bin-path)
xcrun swiftc -parse-as-library -I "$BIN" "$ROOT/tests/R1Policy/main.swift" "$BIN/RebeccAICore.o" -o "$ROOT/.build/r1-policy-check"
FIXTURE=$(mktemp -d "$ROOT/.build/r1-policy-test.XXXXXX")
"$ROOT/.build/r1-policy-check" "$FIXTURE"
