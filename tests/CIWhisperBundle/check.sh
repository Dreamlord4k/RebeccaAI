#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
RUNTIME="$ROOT/.build/RebeccAI.app/Contents/Resources/whisper"
test -x "$RUNTIME/whisper-server"
test -f "$RUNTIME/ggml-whisper-podlodka-turbo-q8_0.bin"
count=0
for binary in "$RUNTIME/whisper-server" "$RUNTIME"/lib/*.dylib; do
  test -f "$binary"
  count=$((count + 1))
  for dependency in $(otool -L "$binary" | awk 'NR > 1 {print $1}'); do
    case "$dependency" in
      @executable_path/lib/*|@loader_path/*|/usr/lib/*|/System/Library/*) ;;
      *) echo "FAIL: external Mach-O dependency $dependency in $binary" >&2; exit 1 ;;
    esac
  done
done
test "$count" -ge 4
if test -f "$RUNTIME/lib/libomp.dylib"; then test -f "$RUNTIME/LICENSE.libomp.txt"; fi
echo "PASS: $count bundled whisper binaries have no external Mach-O dependencies"
