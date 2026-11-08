#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$ROOT/.build/ModuleCache"
CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache" \
  xcrun swiftc -O -module-cache-path "$ROOT/.build/ModuleCache" \
  -framework AppKit \
  "$ROOT/tools/ClipboardFixture.swift" -o "$ROOT/.build/ClipboardFixture"
printf '%s\n' "$ROOT/.build/ClipboardFixture"
