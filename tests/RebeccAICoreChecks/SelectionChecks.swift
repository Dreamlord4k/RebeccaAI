import Foundation
import RebeccAICore

func selectionChecks() -> [(String, Bool)] {
    let ok = CopyFallbackPreconditions(accessibilityTrusted: true, frontmostMatchesFocus: true,
                                       secureInput: false, protectedField: false, selectedRangeLength: 12)
    let denied = CopyFallbackPreconditions(accessibilityTrusted: false, frontmostMatchesFocus: true,
                                           secureInput: false, protectedField: false, selectedRangeLength: 12)
    let secure = CopyFallbackPreconditions(accessibilityTrusted: true, frontmostMatchesFocus: true,
                                           secureInput: true, protectedField: false, selectedRangeLength: 12)
    let protected = CopyFallbackPreconditions(accessibilityTrusted: true, frontmostMatchesFocus: true,
                                              secureInput: false, protectedField: true, selectedRangeLength: 12)
    let focus = CopyFallbackPreconditions(accessibilityTrusted: true, frontmostMatchesFocus: false,
                                          secureInput: false, protectedField: false, selectedRangeLength: 12)
    let empty = CopyFallbackPreconditions(accessibilityTrusted: true, frontmostMatchesFocus: true,
                                          secureInput: false, protectedField: false, selectedRangeLength: 0)

    let accept = CopyDecisionPolicy.decide(CopyFallbackEvidence(
        changeCountDelta: 1, types: ["public.utf8-plain-text"], copiedText: "Привет, 42",
        previousText: "old", selectedRangeLength: 10))
    let timeout = CopyDecisionPolicy.decide(CopyFallbackEvidence(
        changeCountDelta: 0, types: [], copiedText: nil, previousText: "old", selectedRangeLength: 9))
    let race = CopyDecisionPolicy.decide(CopyFallbackEvidence(
        changeCountDelta: 2, types: ["public.utf8-plain-text"], copiedText: "Привет, 42",
        previousText: "old", selectedRangeLength: 9))
    let file = CopyDecisionPolicy.decide(CopyFallbackEvidence(
        changeCountDelta: 1, types: ["public.file-url", "public.utf8-plain-text"],
        copiedText: "file.txt", previousText: "old", selectedRangeLength: 8))
    let noText = CopyDecisionPolicy.decide(CopyFallbackEvidence(
        changeCountDelta: 1, types: ["public.tiff"], copiedText: nil,
        previousText: "old", selectedRangeLength: 8))
    let mismatch = CopyDecisionPolicy.decide(CopyFallbackEvidence(
        changeCountDelta: 1, types: ["public.utf8-plain-text"], copiedText: "short",
        previousText: "old", selectedRangeLength: 9))
    let same = CopyDecisionPolicy.decide(CopyFallbackEvidence(
        changeCountDelta: 1, types: ["public.utf8-plain-text"], copiedText: "old",
        previousText: "old", selectedRangeLength: 3))

    func isRestore(_ decision: CopyFallbackDecision, _ expected: Bool) -> Bool {
        if case .refuse(_, let restore) = decision { return restore == expected }
        return false
    }
    func failure(_ decision: CopyFallbackDecision) -> SelectionCaptureFailure? {
        if case .refuse(let failure, _) = decision { return failure }
        return nil
    }

    return [
        ("copy preflight rejects untrusted, secure, protected, unfocused and empty selection",
         CopyFallbackPolicy.preflight(ok) == nil
            && CopyFallbackPolicy.preflight(denied) == .accessibilityDenied
            && CopyFallbackPolicy.preflight(secure) == .secureInput
            && CopyFallbackPolicy.preflight(protected) == .protectedField
            && CopyFallbackPolicy.preflight(focus) == .focusChanged
            && CopyFallbackPolicy.preflight(empty) == .noSelection),
        ("copy decision accepts only one text change with exact range length",
         accept == .accept("Привет, 42")),
        ("copy decision distinguishes timeout and race",
         failure(timeout) == .copyTimeout && isRestore(timeout, false)
            && failure(race) == .copyRace && isRestore(race, false)),
        ("copy decision rejects files and non-text with restore",
         failure(file) == .notText("public.file-url") && isRestore(file, true)
            && failure(noText) == .notText("public.tiff")),
        ("copy decision rejects length mismatch and repeated clipboard",
         failure(mismatch) == .lengthMismatch(expected: 9, actual: 5) && isRestore(mismatch, true)
            && failure(same) == .copyRace && isRestore(same, true)),
        ("selection normalisation preserves internal structure",
         SelectionText.normalize("\r\n  let x = 1\r\n  print(x)  \r\n") == "let x = 1\n  print(x)"),
        ("selection failure messages stay distinct",
         Set([
            SelectionCaptureFailure.accessibilityDenied.shortMessage,
            SelectionCaptureFailure.noSelection.shortMessage,
            SelectionCaptureFailure.secureInput.shortMessage,
            SelectionCaptureFailure.protectedField.shortMessage,
            SelectionCaptureFailure.focusChanged.shortMessage,
            SelectionCaptureFailure.copyTimeout.shortMessage,
            SelectionCaptureFailure.copyRace.shortMessage,
            SelectionCaptureFailure.clipboardTooLarge.shortMessage,
            SelectionCaptureFailure.clipboardUnreadable.shortMessage,
         ]).count == 9),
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
