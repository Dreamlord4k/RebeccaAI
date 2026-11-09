import Foundation
import RebeccAICore

func selectionChecks() -> [(String, Bool)] {
    return [
        ("selection normalisation preserves internal structure",
         SelectionText.normalize("\r\n  let x = 1\r\n  print(x)  \r\n") == "let x = 1\n  print(x)"),
        ("selection failure messages stay distinct",
         Set([
            SelectionCaptureFailure.accessibilityDenied.shortMessage,
            SelectionCaptureFailure.noSelection.shortMessage,
            SelectionCaptureFailure.secureInput.shortMessage,
            SelectionCaptureFailure.protectedField.shortMessage,
            SelectionCaptureFailure.focusChanged.shortMessage,
            SelectionCaptureFailure.fallbackDisabled.shortMessage,
            SelectionCaptureFailure.ownApplication.shortMessage,
            SelectionCaptureFailure.unavailable("test").shortMessage,
         ]).count == 8),
        ("copy fallback is explicitly disabled when provenance is unknown",
         SelectionCaptureFailure.fallbackDisabled.shortMessage.contains("Copy-fallback отключён")
            && SelectionCaptureFailure.fallbackDisabled.shortMessage.contains("нельзя доказать")),
        ("selection bubble formatting follows length and direction",
         SelectionBubbleFormat.timerSeconds(for: String(repeating: "x", count: 100)) > 10
            && SelectionBubbleFormat.timerSeconds(for: String(repeating: "x", count: 5000)) == 30
            && SelectionBubbleFormat.timerSeconds(for: "x") >= 10
            && SelectionBubbleFormat.timerSeconds(for: "x") < 11
            && SelectionBubbleFormat.detail(for: SelectionTranslation(source: "a", text: "short",
                target: .russian, appName: "A", bundleID: "a")).contains("EN → RU")
            && SelectionBubbleFormat.detail(for: SelectionTranslation(source: "a",
                text: String(repeating: "x", count: 300), target: .english,
                appName: "A", bundleID: "a")).contains("Полностью в чате")
            && SelectionBubbleFormat.preview(String(repeating: "x", count: 700)).hasSuffix("…")),
    ]
}
