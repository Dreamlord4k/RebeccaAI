#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
[ "$(uname -m)" = "arm64" ] || { echo "RebeccAI requires Apple Silicon (arm64)." >&2; exit 1; }
command -v xcrun >/dev/null 2>&1 || { echo "Xcode Command Line Tools are required." >&2; exit 1; }
xcrun --find swift >/dev/null 2>&1 || { echo "Swift toolchain is unavailable; install Command Line Tools." >&2; exit 1; }
mkdir -p "$ROOT/.build/ModuleCache" "$ROOT/.build/u7.1"
mkdir -p "$ROOT/.build/swiftpm-cache" "$ROOT/.build/swiftpm-config" "$ROOT/.build/swiftpm-security"
export CLANG_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
export SWIFT_MODULE_CACHE_PATH="$ROOT/.build/ModuleCache"
export REBECCAI_CHECK_DIR="$ROOT/.build/check-data"
xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox \
  -c debug --product RebeccAICoreChecks
BIN=$(xcrun swift build --package-path "$ROOT" --scratch-path "$ROOT/.build/swiftpm" \
  --cache-path "$ROOT/.build/swiftpm-cache" --config-path "$ROOT/.build/swiftpm-config" \
  --security-path "$ROOT/.build/swiftpm-security" --disable-sandbox \
  -c debug --show-bin-path)
"$BIN/RebeccAICoreChecks"
python3 "$ROOT/scripts/validate-agent-fixtures.py"
python3 "$ROOT/tests/dialogue_metrics_checks.py"
python3 "$ROOT/tests/agent_runner_safety.py"
AGENT_REPORT="agent-deterministic-$$.json"
sh "$ROOT/scripts/check-agent.sh" --mode deterministic --report "$AGENT_REPORT"
rm -rf "$ROOT/.build/${AGENT_REPORT%.json}-checkpoints" "$ROOT/.build/$AGENT_REPORT"
sh "$ROOT/scripts/build-app.sh"
sh "$ROOT/scripts/check-ui.sh"
