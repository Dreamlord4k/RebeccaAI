#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CACHE="$ROOT/.build/ModuleCache"
PRODUCTS="$ROOT/.build/swiftpm/out/Products/Release"
OBJECTS="$ROOT/.build/swiftpm/out/Intermediates.noindex/RebeccAI.build/Release/RebeccAICore-t.build/Objects-normal/arm64"
OUT="$ROOT/.build/ui-checks"
FONTS="$ROOT/resources/fonts"
mkdir -p "$OUT" "$CACHE"
export CLANG_MODULE_CACHE_PATH="$CACHE"
export SWIFT_MODULE_CACHE_PATH="$CACHE"

simple() {
    name=$1
    shift
    xcrun swiftc -module-cache-path "$CACHE" "$@" -o "$OUT/$name"
    "$OUT/$name"
}

simple_main() {
    name=$1
    shift
    xcrun swiftc -parse-as-library -module-cache-path "$CACHE" "$@" -o "$OUT/$name"
    "$OUT/$name"
}

simple_library() {
    name=$1
    shift
    xcrun swiftc -parse-as-library -module-cache-path "$CACHE" "$@" -o "$OUT/$name"
    "$OUT/$name"
}

core() {
    name=$1
    shift
    xcrun swiftc -parse-as-library -module-cache-path "$CACHE" -I "$PRODUCTS" "$@" "$OBJECTS"/*.o -o "$OUT/$name"
    "$OUT/$name"
}

# P1: explicit memory, persistence, request budgeting and management.
simple_main memoryintent "$ROOT/Sources/RebeccAICore/Memory/MemoryRecord.swift" "$ROOT/Sources/RebeccAICore/Memory/MemoryIntent.swift" "$ROOT/tests/MemoryIntent/main.swift"
simple_main memorymigration "$ROOT/Sources/RebeccAICore/Memory/MemoryRecord.swift" "$ROOT/Sources/RebeccAICore/Memory/MemoryStore.swift" "$ROOT/Sources/RebeccAICore/Memory/MemoryService.swift" "$ROOT/tests/MemoryMigration/main.swift"
simple_main memoryprompt "$ROOT/Sources/RebeccAICore/Memory/MemoryRecord.swift" "$ROOT/Sources/RebeccAICore/Memory/MemoryStore.swift" "$ROOT/Sources/RebeccAICore/Memory/MemoryPrompt.swift" "$ROOT/tests/MemoryPrompt/main.swift"
sh "$ROOT/tests/MemoryStore/check.sh"
sh "$ROOT/tests/MemoryRestart/check.sh"
core memoryrunner "$ROOT/tests/MemoryRunner/main.swift"
core memoryaudit "$ROOT/tests/MemoryAudit/main.swift"
core memoryrequest "$ROOT/tests/MemoryRequest/main.swift"
core memoryaware "$ROOT/tests/MemoryAwareModel/main.swift"
core memorymanagement "$ROOT/tests/MemoryManagement/main.swift" "$ROOT/Sources/RebeccAI/Views/MemoryManagementModel.swift"
core memoryaddress "$ROOT/tests/MemoryAddress/main.swift"
simple control-layout "$ROOT/Sources/RebeccAI/Windows/ControlWindowLayout.swift" "$ROOT/tests/U10ControlLayout/main.swift"
sh "$ROOT/tests/U10ControlClose/check.sh"
simple panels "$ROOT/Sources/RebeccAICore/MenuPlacement.swift" "$ROOT/Sources/RebeccAI/Windows/PanelPlacement.swift" "$ROOT/tests/PanelPlacement/main.swift"
simple bubble "$ROOT/Sources/RebeccAI/Windows/SpeechBubblePolicy.swift" "$ROOT/Sources/RebeccAI/Windows/PanelPlacement.swift" "$ROOT/tests/SpeechBubble/main.swift"
simple hud "$ROOT/Sources/RebeccAI/Views/HUDHistory.swift" "$ROOT/tests/HUDHistory/main.swift"
sh "$ROOT/tests/ChatScroll/check.sh"
sh "$ROOT/tests/ChatCopy/check.sh"
sh "$ROOT/tests/ToolPresentation/check.sh"
sh "$ROOT/tests/ProcessTree/check.sh"
sh "$ROOT/tests/ResourceSampler/check.sh"
simple ndjson "$ROOT/Sources/RebeccAICore/LLM/NDJSONFramer.swift" "$ROOT/tests/NDJSON/main.swift"
simple chatmarkup "$ROOT/Sources/RebeccAI/Views/ChatMarkup.swift" "$ROOT/tests/ChatMarkup/main.swift"
simple input-sizing "$ROOT/Sources/RebeccAI/Views/ChatInputSizing.swift" "$ROOT/tests/ChatInputSizing/main.swift"
simple attachment "$ROOT/Sources/RebeccAI/Windows/HistoryPresentationPolicy.swift" "$ROOT/Sources/RebeccAI/Windows/ChatAttachmentPolicy.swift" "$ROOT/Sources/RebeccAI/Windows/PanelPlacement.swift" "$ROOT/tests/ChatAttachment/main.swift"
simple telemetry "$ROOT/Sources/RebeccAICore/LLM/OllamaTelemetry.swift" "$ROOT/tests/OllamaTelemetry/main.swift"
simple singleinstance "$ROOT/Sources/RebeccAI/App/SingleInstanceLock.swift" "$ROOT/tests/SingleInstance/main.swift"
simple appstorage "$ROOT/Sources/RebeccAI/App/AppStoragePaths.swift" "$ROOT/tests/AppStoragePaths/main.swift"
simple gpuprovider "$ROOT/Sources/RebeccAI/Adapters/GPUProvider.swift" "$ROOT/tests/GPUProvider/main.swift"
xcrun swiftc -module-cache-path "$CACHE" "$ROOT/tests/FontCoverage/main.swift" -o "$OUT/fontcoverage"
REBECCAI_FONT_DIR="$FONTS" "$OUT/fontcoverage"
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" "$ROOT/Sources/RebeccAI/Views/InterfaceTypography.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignTokens.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignPrimitives.swift" "$ROOT/Sources/RebeccAI/Views/TypographyPreview.swift" "$ROOT/tests/TypographySnapshot/main.swift" -o "$OUT/typography"
REBECCAI_FONT_DIR="$FONTS" "$OUT/typography" "$ROOT/.build/u7.2"
core contrast "$ROOT/tests/Contrast/main.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceTheme.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceTypography.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignTokens.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignPrimitives.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceAccessibility.swift"
"$OUT/contrast" --ui-redesign
core stream "$ROOT/tests/OllamaStream/main.swift"
core modelprocess "$ROOT/tests/ModelProcess/main.swift" "$ROOT/Sources/RebeccAI/Adapters/ModelProcessSampler.swift"
core spritecache "$ROOT/tests/SpriteCache/main.swift" "$ROOT/Sources/RebeccAI/Views/MascotSprite.swift"
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" -I "$PRODUCTS" "$ROOT/tests/SpritePack/main.swift" "$ROOT/Sources/RebeccAI/Views/MascotSprite.swift" "$OBJECTS"/*.o -o "$OUT/spritepack"
"$OUT/spritepack" "$ROOT/.build/RebeccAI.app/Contents/Resources/characters"
test -s "$ROOT/.build/RebeccAI.app/Contents/Resources/sounds/reminder.wav" || {
    echo "FAIL: reminder sound missing from app bundle" >&2
    exit 1
}
echo "PASS: reminder sound bundled"
core reported "$ROOT/tests/ReportedRunner/main.swift" "$ROOT/Sources/RebeccAI/App/ReportedToolRunner.swift" "$ROOT/Sources/RebeccAI/App/ToolPresentation.swift" "$ROOT/Sources/RebeccAI/Views/ToolResultText.swift"
core textediting "$ROOT/tests/TextEditing/main.swift" "$ROOT/Sources/RebeccAI/Views/ChatInput.swift" "$ROOT/Sources/RebeccAI/Views/ChatInputSizing.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceTypography.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignTokens.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignPrimitives.swift" "$ROOT/Sources/RebeccAI/App/ApplicationMenu.swift"
core settingsviewmodel "$ROOT/tests/SettingsViewModel/main.swift" "$ROOT/Sources/RebeccAI/Views/SettingsViewModel.swift" "$ROOT/Sources/RebeccAI/App/AppStoragePaths.swift" "$ROOT/Sources/RebeccAI/Adapters/FullscreenAccess.swift"
core viewmodel "$ROOT/tests/ChatViewModel/main.swift" "$ROOT/Sources/RebeccAI/Views/ChatViewModel.swift" "$ROOT/Sources/RebeccAI/Views/ChatViewModel+Conversations.swift" "$ROOT/Sources/RebeccAI/Views/ToolResultText.swift" "$ROOT/Sources/RebeccAI/App/ToolPresentation.swift"
core c2viewmodel "$ROOT/tests/C2ChatViewModel/main.swift" "$ROOT/Sources/RebeccAI/Views/ChatViewModel.swift" "$ROOT/Sources/RebeccAI/Views/ChatViewModel+Conversations.swift" "$ROOT/Sources/RebeccAI/Views/ToolResultText.swift" "$ROOT/Sources/RebeccAI/App/ToolPresentation.swift"
core approval "$ROOT/tests/InlineApproval/main.swift" "$ROOT/Sources/RebeccAI/Windows/ApprovalCoordinator.swift" "$ROOT/Sources/RebeccAI/Views/ApprovalView.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceTheme.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceTypography.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignTokens.swift" "$ROOT/Sources/RebeccAI/Views/Redesign/DesignPrimitives.swift" "$ROOT/Sources/RebeccAI/Views/InterfaceAccessibility.swift"
xcrun swiftc -parse-as-library -module-cache-path "$CACHE" -I "$PRODUCTS" "$ROOT/tests/AgentEvaluation/CancelChoiceProbe.swift" "$ROOT/Sources/RebeccAI/Views/ChatViewModel.swift" "$ROOT/Sources/RebeccAI/Views/ChatViewModel+Conversations.swift" "$ROOT/Sources/RebeccAI/Views/ToolResultText.swift" "$ROOT/Sources/RebeccAI/App/ToolPresentation.swift" "$OBJECTS"/*.o -o "$OUT/selection"
"$OUT/selection" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["cancelled"] and d["statusRecorded"] and not d["dispatches"] and d["saves"] == 0; print("PASS: cancellation and selected-result history")'

# A1: real local whisper adapter; explicit SKIP (not a false PASS) when absent.
if [ -x /opt/homebrew/bin/whisper-server ] &&    [ -f "$ROOT/.build/whisper-models/bond005-q8_0.bin" ]; then
  sh "$ROOT/tests/A1VoiceWhisper/run.sh"
  echo "PASS: A1 whisper adapter"
else
  echo "SKIP: A1 whisper adapter (local runtime/model not installed)"
fi

sh "$ROOT/tests/U10Design/check.sh"

sh "$ROOT/scripts/check-u10-gallery.sh"
