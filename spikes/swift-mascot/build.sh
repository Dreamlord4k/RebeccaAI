#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
APP="$ROOT/.build/MascotSpike.app"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$ROOT/.build/ModuleCache"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache" \
  xcrun swiftc -O -parse-as-library -module-cache-path "$ROOT/.build/ModuleCache" \
  -framework AppKit "$ROOT/MascotSpike.swift" -o "$APP/Contents/MacOS/MascotSpike"
printf '%s\n' "$APP/Contents/MacOS/MascotSpike"
