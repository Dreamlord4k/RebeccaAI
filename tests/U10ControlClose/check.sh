#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "$ROOT/.build/u10"
xcrun swiftc -parse-as-library -module-cache-path "$ROOT/.build/ModuleCache" \
  "$ROOT/Sources/RebeccAI/Windows/ControlCenterWindow.swift" \
  "$ROOT/tests/U10ControlClose/main.swift" -o "$ROOT/.build/u10/control-close"
"$ROOT/.build/u10/control-close"
