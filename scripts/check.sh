#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
mkdir -p "$ROOT/.build/swiftpm-cache" "$ROOT/.build/swiftpm-config" "$ROOT/.build/swiftpm-security"
export CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
export SWIFT_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
export REBECCAI_CHECK_DIR="$ROOT/.build/check-data"
xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox \
  -c debug --product RebeccAICoreChecks
BIN=$(xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox \
  -c debug --show-bin-path)
"$BIN/RebeccAICoreChecks"
sh "$ROOT/scripts/build-app.sh"
sh "$ROOT/scripts/check-ui.sh"
