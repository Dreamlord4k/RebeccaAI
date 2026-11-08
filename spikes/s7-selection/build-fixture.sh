#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache" \
  xcrun swiftc -O -module-cache-path "$ROOT/.build/ModuleCache" \
  -framework AppKit -framework ApplicationServices -framework Carbon \
  "$ROOT/tools/SelectionFixture.swift" -o "$ROOT/.build/SelectionFixture"
printf '%s\n' "$ROOT/.build/SelectionFixture"
