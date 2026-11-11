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
printf '%s\n' "$APP"
