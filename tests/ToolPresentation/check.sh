#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
CACHE="$ROOT/.build/ModuleCache"
if [ -f "$ROOT/.build/swiftpm/out/Products/Release/RebeccAICore.swiftmodule" ]; then
  CONFIG=Release
else
  CONFIG=Debug
fi
PRODUCTS="$ROOT/.build/swiftpm/out/Products/$CONFIG"
OBJECTS="$ROOT/.build/swiftpm/out/Intermediates.noindex/RebeccAI.build/$CONFIG/RebeccAICore-t.build/Objects-normal/arm64"
OUT="$ROOT/.build/ui-checks"
mkdir -p "$CACHE" "$OUT"
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" -I "$PRODUCTS" \
  "$ROOT/tests/ToolPresentation/main.swift" \
  "$ROOT/Sources/RebeccAI/App/ToolPresentation.swift" \
  "$ROOT/Sources/RebeccAI/Views/ToolResultText.swift" \
  "$OBJECTS"/*.o -o "$OUT/toolpresentation"
"$OUT/toolpresentation"
