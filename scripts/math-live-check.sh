#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
export REBECCAI_MODEL_NAME="${REBECCAI_MODEL_NAME:-gemma4:e4b}"
export REBECCAI_TOP_K="${REBECCAI_TOP_K:-64}"
export REBECCAI_TOP_P="${REBECCAI_TOP_P:-0.95}"
export REBECCAI_CONTEXT_TOKENS="${REBECCAI_CONTEXT_TOKENS:-8192}"
export REBECCAI_THINKING="${REBECCAI_THINKING:-auto}"
SCRATCH="${REBECCAI_MATH_SCRATCH:-$ROOT/.build/math-swiftpm}"
PRODUCTS="$SCRATCH/out/Products/Debug"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
OUT="${REBECCAI_MATH_LIVE_DIR:-$ROOT/.build/math-live-$STAMP}"
REPORT="$OUT/report.json"
CHECKPOINTS="$OUT/checkpoints"

if [ -f "$ROOT/.build/s8c-dialogues.lock" ] && lsof "$ROOT/.build/s8c-dialogues.lock" >/dev/null 2>&1; then
  echo "Another live agent/dialogue run holds s8c-dialogues.lock; retry later." >&2
  exit 2
fi
if pgrep -f 'r1-baseline.py' >/dev/null 2>&1 || pgrep -f 'check-agent.py --mode live' >/dev/null 2>&1; then
  echo "Another R1/live model run is active; refuse to start a second model." >&2
  exit 2
fi

sh "$ROOT/scripts/fetch-math-runtime.sh"
mkdir -p "$OUT" "$CHECKPOINTS"

xcrun swift build --package-path "$ROOT" --scratch-path "$SCRATCH" \
  --cache-path "$SCRATCH-cache" --config-path "$SCRATCH-config" \
  --security-path "$SCRATCH-security" --disable-sandbox \
  -c debug --product RebeccAICoreChecks >/dev/null

xcrun swiftc -parse-as-library -I "$PRODUCTS" \
  "$ROOT/tests/AgentEvaluation/MathLiveProbe.swift" \
  "$ROOT/tests/AgentEvaluation/RetryModel.swift" \
  "$ROOT/tests/AgentEvaluation/ComparisonSupport.swift" \
  "$PRODUCTS/RebeccAICore.o" -o "$OUT/math-live-probe"

REBECCAI_MATH_RUNTIME="${REBECCAI_MATH_RUNTIME:-$ROOT/.build/math-runtime}" \
REBECCAI_MATH_WORKER="${REBECCAI_MATH_WORKER:-$ROOT/resources/math/math_worker.py}" \
  "$OUT/math-live-probe" "$ROOT" "$CHECKPOINTS" "$REPORT"

echo "$REPORT"
