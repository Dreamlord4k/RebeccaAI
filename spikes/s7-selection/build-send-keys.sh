#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache" \
  xcrun swiftc -O -module-cache-path "$ROOT/.build/ModuleCache" \
  -framework AppKit -framework Carbon \
  "$ROOT/tools/SendKeys.swift" -o "$ROOT/.build/SendKeys"
printf '%s\n' "$ROOT/.build/SendKeys"
