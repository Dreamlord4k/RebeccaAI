#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
OUT="$ROOT/.build/a1-recognition-checks"
xcrun swiftc -O -parse-as-library \
  "$ROOT/Sources/RebeccAICore/Voice/TranscriptEvent.swift" \
  "$ROOT/Sources/RebeccAICore/Voice/AudioCaptureSession.swift" \
  "$ROOT/Sources/RebeccAICore/Voice/RecognitionStream.swift" \
  "$ROOT/tests/A1VoiceRecognition/main.swift" \
  -o "$OUT"
"$OUT"
