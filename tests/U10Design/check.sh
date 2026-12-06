#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$ROOT"
CACHE="$ROOT/.build/ModuleCache"
PRODUCTS="$ROOT/.build/swiftpm/out/Products/Release"
OBJECTS="$ROOT/.build/swiftpm/out/Intermediates.noindex/RebeccAI.build/Release/RebeccAICore-t.build/Objects-normal/arm64"
mkdir -p "$ROOT/.build/u10"
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" -I "$PRODUCTS" \
  "$ROOT/tests/U10Design/main.swift" \
  "$ROOT/Sources/RebeccAI/Views/Redesign/DesignTokens.swift" \
  "$ROOT/Sources/RebeccAI/Views/Redesign/DesignPrimitives.swift" \
  "$ROOT/Sources/RebeccAI/Views/Redesign/PixelMark.swift" \
  "$ROOT/Sources/RebeccAI/Views/Redesign/ComponentGallery.swift" \
  "$ROOT/Sources/RebeccAI/Views/InterfaceTypography.swift" \
  "$ROOT/Sources/RebeccAI/Views/InterfaceTheme.swift" \
  "$ROOT/Sources/RebeccAI/Views/InterfaceAccessibility.swift" \
  "$OBJECTS"/*.o -o "$ROOT/.build/u10/design-checks"
REBECCAI_FONT_DIR="$ROOT/resources/fonts" "$ROOT/.build/u10/design-checks" --ui-redesign

REBECCAI_FONT_DIR="$ROOT/.build/u10/missing-fonts" "$ROOT/.build/u10/design-checks" --ui-redesign --font-fallback
