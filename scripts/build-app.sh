#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
[ "$(uname -m)" = "arm64" ] || { echo "RebeccAI requires Apple Silicon (arm64)." >&2; exit 1; }
command -v xcrun >/dev/null 2>&1 || { echo "Xcode Command Line Tools are required." >&2; exit 1; }
xcrun --find swift >/dev/null 2>&1 || { echo "Swift toolchain is unavailable; install Command Line Tools." >&2; exit 1; }
VERSION="${REBECCAI_VERSION:-0.1.0}"
BUILD="${REBECCAI_BUILD:-1}"
mkdir -p "$ROOT/.build/ModuleCache"
mkdir -p "$ROOT/.build/swiftpm-cache" "$ROOT/.build/swiftpm-config" "$ROOT/.build/swiftpm-security"
export CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
export SWIFT_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox \
  -c release --product RebeccAI -debug-info-format none
BIN=$(xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox -c release --show-bin-path)
APP="$ROOT/.build/RebeccAI.app"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/RebeccAI" "$APP/Contents/MacOS/RebeccAI.new"
mv -f "$APP/Contents/MacOS/RebeccAI.new" "$APP/Contents/MacOS/RebeccAI"
cp "$ROOT/resources/Info.plist" "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources/characters" "$APP/Contents/Resources/fonts"
cp -R "$BIN/SwiftMath_SwiftMath.bundle" "$APP/Contents/Resources/"
rsync -a --delete --exclude='.DS_Store' "$ROOT/characters/" "$APP/Contents/Resources/characters/"
rsync -a --delete --exclude='.DS_Store' "$ROOT/resources/fonts/" "$APP/Contents/Resources/fonts/"
mkdir -p "$APP/Contents/Resources/design"
rsync -a --delete "$ROOT/design/tokens/" "$APP/Contents/Resources/design/"
mkdir -p "$APP/Contents/Resources/sounds"
rsync -a --delete --exclude='.DS_Store' "$ROOT/resources/sounds/" "$APP/Contents/Resources/sounds/"
mkdir -p "$APP/Contents/Resources/math"
cp "$ROOT/resources/math/math_worker.py" "$APP/Contents/Resources/math/math_worker.py"
cp "$ROOT/resources/math/THIRD_PARTY_LICENSES.md" "$APP/Contents/Resources/math/THIRD_PARTY_LICENSES.md"
if [ -x "$ROOT/.build/math-runtime/python/bin/python3" ] && \
   "$ROOT/.build/math-runtime/python/bin/python3" -I -c 'import sympy, mpmath' >/dev/null 2>&1; then
  mkdir -p "$APP/Contents/Resources/math-runtime"
  rsync -a --delete "$ROOT/.build/math-runtime/python/" "$APP/Contents/Resources/math-runtime/python/"
elif [ "${REBECCAI_REQUIRE_MATH_RUNTIME:-0}" = "1" ]; then
  echo "math runtime is missing or invalid; run scripts/fetch-math-runtime.sh" >&2
  exit 1
else
  echo "warning: math runtime is missing or invalid; run scripts/fetch-math-runtime.sh for a working math tool" >&2
fi
WHISPER_SERVER="/opt/homebrew/bin/whisper-server"
WHISPER_MODEL="$ROOT/.build/whisper-models/bond005-q8_0.bin"
WHISPER_SHA="4f790d4b6f402815e902d95146f67b083330ea6d4b6baf7d9873c2ea1f48d930"
WHISPER_OK=1
if [ -f "$WHISPER_MODEL" ]; then
  ACTUAL_SHA=$(shasum -a 256 "$WHISPER_MODEL" | awk '{print $1}')
  if [ "$ACTUAL_SHA" != "$WHISPER_SHA" ]; then
    echo "whisper model SHA-256 mismatch: $ACTUAL_SHA" >&2
    WHISPER_OK=0
  fi
else
  WHISPER_OK=0
fi
if [ ! -x "$WHISPER_SERVER" ]; then
  WHISPER_OK=0
fi
if [ "$WHISPER_OK" = "1" ]; then
  WHISPER_DIR="$APP/Contents/Resources/whisper"
  rm -rf "$WHISPER_DIR"
  if sh "$ROOT/scripts/bundle-whisper-runtime.sh" "$WHISPER_SERVER" "$WHISPER_MODEL" "$WHISPER_DIR"; then
    du -sh "$WHISPER_DIR"
  else
    rm -rf "$WHISPER_DIR"
    if [ "${REBECCAI_REQUIRE_WHISPER:-0}" = "1" ]; then exit 1; fi
    echo "warning: whisper runtime could not be bundled; dictation will be unavailable" >&2
  fi
elif [ "${REBECCAI_REQUIRE_WHISPER:-0}" = "1" ]; then
  echo "whisper runtime/model missing or invalid; run scripts/fetch-whisper-runtime.sh" >&2
  exit 1
else
  echo "warning: whisper runtime/model missing; dictation will report unavailable (run scripts/fetch-whisper-runtime.sh)" >&2
fi
printf '%s\n' "$APP"
