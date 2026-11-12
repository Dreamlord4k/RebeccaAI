#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
MODEL_DIR="$ROOT/.build/whisper-models"
MODEL="$MODEL_DIR/bond005-q8_0.bin"
URL="https://huggingface.co/JoaoZaokk/whisper-podlodka-turbo-ggml/resolve/main/ggml-whisper-podlodka-turbo-q8_0.bin"
EXPECTED="4f790d4b6f402815e902d95146f67b083330ea6d4b6baf7d9873c2ea1f48d930"

command -v /opt/homebrew/bin/whisper-server >/dev/null 2>&1 || {
  echo "whisper-server is missing. Install it with: brew install whisper-cpp" >&2
  exit 1
}
mkdir -p "$MODEL_DIR"
if [ ! -f "$MODEL" ]; then
  echo "Downloading bond005 q8_0 (874 MB) from $URL"
  curl -L --fail --retry 3 -o "$MODEL.part" "$URL"
  mv "$MODEL.part" "$MODEL"
fi
ACTUAL=$(shasum -a 256 "$MODEL" | awk '{print $1}')
if [ "$ACTUAL" != "$EXPECTED" ]; then
  echo "SHA-256 mismatch for $MODEL" >&2
  echo "expected: $EXPECTED" >&2
  echo "actual:   $ACTUAL" >&2
  exit 1
fi
echo "PASS whisper model SHA-256: $ACTUAL"
echo "model: $MODEL"
echo "runtime: /opt/homebrew/bin/whisper-server"
