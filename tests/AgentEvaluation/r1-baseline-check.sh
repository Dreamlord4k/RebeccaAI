#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
BUILD="$ROOT/.build"
CACHE="$BUILD/ModuleCache"
export CLANG_MODULE_CACHE_PATH="$CACHE" SWIFT_MODULE_CACHE_PATH="$CACHE"
xcrun swift build --package-path "$ROOT" --scratch-path "$BUILD/swiftpm" \
  --cache-path "$BUILD/swiftpm-cache" --config-path "$BUILD/swiftpm-config" \
  --security-path "$BUILD/swiftpm-security" --disable-sandbox -c debug --product RebeccAICoreChecks
PRODUCTS="$BUILD/swiftpm/out/Products/Debug"
xcrun swiftc -parse-as-library -I "$PRODUCTS" "$ROOT/tests/AgentEvaluation/R1BaselinePorts.swift" \
  "$ROOT/tests/AgentEvaluation/R1BaselineModel.swift" "$ROOT/tests/AgentEvaluation/R1BaselineProbe.swift" \
  "$ROOT/tests/AgentEvaluation/ComparisonSupport.swift" "$ROOT/Sources/RebeccAI/Views/ToolResultText.swift" \
  "$PRODUCTS/RebeccAICore.o" -o "$BUILD/r1-baseline-probe"
xcrun swiftc -parse-as-library -I "$PRODUCTS" "$ROOT/tests/AgentEvaluation/R1BaselinePorts.swift" \
  "$ROOT/tests/AgentEvaluation/R1BaselineSafetyCheck.swift" "$PRODUCTS/RebeccAICore.o" -o "$BUILD/r1-baseline-safety"
TEMP=$(mktemp -d "$BUILD/r1-baseline-safety.XXXXXX")
"$BUILD/r1-baseline-safety" "$TEMP/fixture"
python3 "$ROOT/scripts/r1-inventory-check.py"
python3 "$ROOT/scripts/r1-baseline.py" --output unused --validate-only
python3 "$ROOT/tests/AgentEvaluation/r1_oracle_checks.py"
python3 "$ROOT/tests/AgentEvaluation/r1_grade_checks.py"
python3 "$ROOT/tests/AgentEvaluation/r1_specs_checks.py"
python3 "$ROOT/tests/AgentEvaluation/r1_answers_checks.py"
python3 "$ROOT/tests/AgentEvaluation/r1_metrics_checks.py"
python3 "$ROOT/tests/AgentEvaluation/r1_verify_checks.py"
python3 "$ROOT/tests/AgentEvaluation/r1_urls_checks.py"
python3 "$ROOT/tests/AgentEvaluation/r1_dispatch_checks.py"
