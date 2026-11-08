#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache" \
  xcrun swiftc -O -module-cache-path "$ROOT/.build/ModuleCache" \
  -framework AppKit -framework CoreGraphics \
  "$ROOT/tools/ClickAt.swift" -o "$ROOT/.build/ClickAt"
printf '%s\n' "$ROOT/.build/ClickAt"
