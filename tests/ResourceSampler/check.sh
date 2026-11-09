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
  "$ROOT/tests/ResourceSampler/main.swift" \
  "$ROOT/Sources/RebeccAI/App/ResourceSampler.swift" \
  "$ROOT/Sources/RebeccAI/Adapters/ProcessTreeSampler.swift" \
  "$ROOT/Sources/RebeccAI/Adapters/ModelProcessSampler.swift" \
  "$ROOT/Sources/RebeccAI/Adapters/GPUProvider.swift" \
  "$ROOT/Sources/RebeccAI/Adapters/SystemAdapter.swift" \
  "$ROOT/Sources/RebeccAI/Adapters/ProcessCollector.swift" \
  "$OBJECTS"/*.o -o "$OUT/resourcesampler"
"$OUT/resourcesampler"
