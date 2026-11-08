import Foundation

public struct CopyFallbackPreconditions: Equatable, Sendable {
    public var accessibilityTrusted: Bool
    public var frontmostMatchesFocus: Bool
    public var secureInput: Bool
    public var protectedField: Bool
    public var selectedRangeLength: Int

    public init(accessibilityTrusted: Bool, frontmostMatchesFocus: Bool,
                secureInput: Bool, protectedField: Bool, selectedRangeLength: Int) {
        self.accessibilityTrusted = accessibilityTrusted
        self.frontmostMatchesFocus = frontmostMatchesFocus
        self.secureInput = secureInput
        self.protectedField = protectedField
        self.selectedRangeLength = selectedRangeLength
    }
}

public enum CopyFallbackPolicy {
    public static let copyDeadlineMilliseconds = 300
    public static let pollStepMilliseconds = 10
    public static let snapshotByteLimit = 8 * 1024 * 1024
    public static let snapshotItemLimit = 64
    public static let snapshotTypeLimit = 256

    /// Nothing is copied unless AX can prove the focused element, the absence of
    /// protection, and a non-empty selected range.
    public static func preflight(_ value: CopyFallbackPreconditions) -> SelectionCaptureFailure? {
        guard value.accessibilityTrusted else { return .accessibilityDenied }
        guard !value.secureInput else { return .secureInput }
        guard !value.protectedField else { return .protectedField }
        guard value.frontmostMatchesFocus else { return .focusChanged }
        guard value.selectedRangeLength > 0 else { return .noSelection }
        return nil
    }

    public static let forbiddenTypes: Set<String> = [
        "public.file-url", "NSFilenamesPboardType", "com.apple.finder.node",
        "com.apple.pasteboard.promised-file-url", "com.apple.NSFilePromiseItemMetaData",
        "public.tiff", "public.png", "public.jpeg", "public.heic", "public.pdf",
        "com.apple.webarchive",
    ]
}

public struct CopyFallbackEvidence: Equatable, Sendable {
    public var changeCountDelta: Int
    public var types: [String]
    public var copiedText: String?
    public var previousText: String?
    public var selectedRangeLength: Int

    public init(changeCountDelta: Int, types: [String], copiedText: String?,
                previousText: String?, selectedRangeLength: Int) {
        self.changeCountDelta = changeCountDelta
        self.types = types
        self.copiedText = copiedText
        self.previousText = previousText
        self.selectedRangeLength = selectedRangeLength
    }
}

public enum CopyFallbackDecision: Equatable, Sendable {
    case accept(String)
    /// `restore` is true only when the new pasteboard content is plausibly ours
    /// or harmless to replace. A foreign/newer user copy is never overwritten.
    case refuse(SelectionCaptureFailure, restore: Bool)
}

public enum CopyDecisionPolicy {
    public static func decide(_ evidence: CopyFallbackEvidence) -> CopyFallbackDecision {
        guard evidence.changeCountDelta != 0 else {
            return .refuse(.copyTimeout, restore: false)
        }
        guard evidence.changeCountDelta == 1 else {
            return .refuse(.copyRace, restore: false)
        }
        if let forbidden = evidence.types.first(where: CopyFallbackPolicy.forbiddenTypes.contains) {
            return .refuse(.notText(forbidden), restore: true)
        }
        guard let text = evidence.copiedText, !text.isEmpty else {
            return .refuse(.noSelection, restore: true)
        }
        guard text.utf16.count == evidence.selectedRangeLength else {
            return .refuse(.lengthMismatch(expected: evidence.selectedRangeLength,
                                          actual: text.utf16.count), restore: true)
        }
        if let previous = evidence.previousText, text == previous {
            return .refuse(.copyRace, restore: true)
        }
        return .accept(text)
    }
}
