#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PRODUCTS="$ROOT/.build/swiftpm/out/Products/Release"
OBJECTS="$ROOT/.build/swiftpm/out/Intermediates.noindex/RebeccAI.build/Release/RebeccAICore-t.build/Objects-normal/arm64"
xcrun swiftc -parse-as-library -module-cache-path "$ROOT/.build/ModuleCache" -I "$PRODUCTS" \
 "$ROOT/tests/InlineApproval/main.swift" "$ROOT/Sources/RebeccAI/Windows/ApprovalCoordinator.swift" \
 "$ROOT/Sources/RebeccAI/Views/ApprovalView.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceTheme.swift" \
 "$ROOT/Sources/RebeccAI/Views/InterfaceTypography.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceAccessibility.swift" \
 "$ROOT/Sources/RebeccAI/Views/Redesign/DesignTokens.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignPrimitives.swift" \
 "$OBJECTS"/*.o -o "$ROOT/.build/u10/approval-checks"
"$ROOT/.build/u10/approval-checks" --ui-redesign
