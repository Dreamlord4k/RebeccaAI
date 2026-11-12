#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
CORE_BUILD="$ROOT/.build/swiftpm/out/Products/Debug"
OUT="$ROOT/.build/a1-whisper-adapter"
if [ ! -x /opt/homebrew/bin/whisper-server ]; then
  echo "SKIP: /opt/homebrew/bin/whisper-server is not installed"
  exit 0
fi
xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox \
  -c debug --product RebeccAICore >/dev/null
xcrun swiftc -O -parse-as-library -I "$CORE_BUILD" \
  "$ROOT/Sources/RebeccAI/Adapters/AudioCaptureAdapter.swift" \
  "$ROOT/Sources/RebeccAI/Adapters/WhisperSegmentRecognizer.swift" \
  "$ROOT/tests/A1VoiceWhisper/main.swift" \
  "$CORE_BUILD/libRebeccAICore.a" \
  -framework AVFoundation -framework CoreAudio -o "$OUT"
cd "$ROOT"
"$OUT" "$@"
