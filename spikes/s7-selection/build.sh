#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
APP="$ROOT/.build/S7SelectionSpike.app"
mkdir -p "$APP/Contents/MacOS" "$ROOT/.build/ModuleCache"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache" \
  xcrun swiftc -O -parse-as-library -module-cache-path "$ROOT/.build/ModuleCache" \
  -framework AppKit -framework ApplicationServices -framework Carbon \
  "$ROOT/Sources/AXSelection.swift" \
  "$ROOT/Sources/PasteboardSnapshot.swift" \
  "$ROOT/Sources/SelectionCapture.swift" \
  "$ROOT/Sources/SpikeLog.swift" \
  "$ROOT/Sources/SpikePanel.swift" \
  "$ROOT/SelectionSpike.swift" \
  -o "$APP/Contents/MacOS/SelectionSpike"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
printf '%s\n' "$APP/Contents/MacOS/SelectionSpike"
