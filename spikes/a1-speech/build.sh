#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
OUT="$ROOT/.build/a1-speech"
xcrun swiftc -O -o "$OUT" "$ROOT/spikes/a1-speech/main.swift" \
  -framework Speech -framework AVFoundation
echo "built $OUT"
