#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
mkdir -p "$ROOT/.build/swiftpm-cache" "$ROOT/.build/swiftpm-config" "$ROOT/.build/swiftpm-security"
export CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
export SWIFT_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox \
  -c release --product RebeccAI -debug-info-format none
BIN=$(xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox -c release --show-bin-path)
APP="$ROOT/.build/RebeccAI.app"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/RebeccAI" "$APP/Contents/MacOS/RebeccAI.new"
mv -f "$APP/Contents/MacOS/RebeccAI.new" "$APP/Contents/MacOS/RebeccAI"
cp "$ROOT/resources/Info.plist" "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources/characters"
rsync -r --exclude='.DS_Store' "$ROOT/characters/" "$APP/Contents/Resources/characters/"
printf '%s\n' "$APP"
