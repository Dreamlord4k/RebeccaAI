#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache" \
  xcrun swiftc -O -module-cache-path "$ROOT/.build/ModuleCache" \
  -framework AppKit -framework ApplicationServices \
  "$ROOT/tools/AXSelect.swift" -o "$ROOT/.build/AXSelect"
printf '%s\n' "$ROOT/.build/AXSelect"
