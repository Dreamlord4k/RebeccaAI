import Foundation

/// Draft insertion policy for dictation. Offsets are UTF-16 units, matching
/// NSTextView/NSRange. The voice region is replaced by revision, never appended.
public struct VoiceDraftSession: Sendable, Equatable {
    public let requestID: UUID
    public let chatID: UUID
    public let baseText: String
    public private(set) var currentText: String
    public private(set) var manualEditDetected = false
    public private(set) var voiceRange: Range<Int>?
    private var lastVoiceText = ""
    private var closed = false
    private let selectionText: String

    public init(requestID: UUID, chatID: UUID, baseText: String,
                selection: Range<Int>? = nil) {
        self.requestID = requestID
        self.chatID = chatID
        self.baseText = baseText
        self.currentText = baseText
        let length = (baseText as NSString).length
        let lower = max(0, min(selection?.lowerBound ?? length, length))
        let upper = max(lower, min(selection?.upperBound ?? lower, length))
        self.voiceRange = lower..<upper
        self.selectionText = (baseText as NSString).substring(
            with: NSRange(location: lower, length: upper - lower))
    }

    /// Apply a partial/final hypothesis if IDs and the voice region still match.
    @discardableResult
    public mutating func apply(text: String, requestID: UUID, chatID: UUID,
                               isFinal: Bool = false) -> String? {
        guard !closed, requestID == self.requestID, chatID == self.chatID else { return nil }
        defer { if isFinal { closed = true } }
        guard let range = voiceRange, isIntact(range) else {
            if isFinal {
                return appendFinal(text)
            }
            return nil
        }
        // A manual edit outside the voice region must not block replacement of
        // the still-intact voice region by the final revision.
        currentText = replace(range, with: text)
        voiceRange = range.lowerBound..<(range.lowerBound + (text as NSString).length)
        lastVoiceText = text
        return currentText
    }

    /// User typed during dictation. Preserve their text; stop replacing it.
    public mutating func noteManualEdit(_ newText: String) {
        guard newText != currentText else { return }
        manualEditDetected = true
        if !lastVoiceText.isEmpty {
            let source = newText as NSString
            let range = source.range(of: lastVoiceText)
            if range.location != NSNotFound {
                let before = range.location == 0 ? nil : source.character(at: range.location - 1)
                let after = NSMaxRange(range) >= source.length
                    ? nil : source.character(at: NSMaxRange(range))
                let whitespace = CharacterSet.whitespacesAndNewlines
                let beforeOK = before.map { CharacterSet(charactersIn: String(UnicodeScalar($0)!)).isSubset(of: whitespace) } ?? true
                let afterOK = after.map { CharacterSet(charactersIn: String(UnicodeScalar($0)!)).isSubset(of: whitespace) } ?? true
                voiceRange = beforeOK && afterOK
                    ? range.location..<NSMaxRange(range) : nil
            } else {
                voiceRange = nil
            }
        } else {
            voiceRange = nil
        }
        currentText = newText
    }

    /// Cancel: remove only an unchanged voice region; keep manual edits.
    public mutating func cancel() -> String {
        if let range = voiceRange, isIntact(range) {
            currentText = replace(range, with: selectionText)
            voiceRange = range.lowerBound..<(range.lowerBound + (selectionText as NSString).length)
        }
        lastVoiceText = ""
        manualEditDetected = false
        closed = true
        return currentText
    }

    /// Final without an intact region is appended at the end, never deleting
    /// the user's manual edit.
    private mutating func appendFinal(_ text: String) -> String {
        guard !text.isEmpty else { return currentText }
        var addition = text
        // A growing segment's final normally starts with the last partial.
        // Do not append that prefix twice after a manual edit inside the region.
        if !lastVoiceText.isEmpty, text.hasPrefix(lastVoiceText) {
            addition = String(text.dropFirst(lastVoiceText.count))
                .trimmingCharacters(in: .whitespaces)
        }
        guard !addition.isEmpty else { return currentText }
        let separator = currentText.isEmpty || currentText.hasSuffix(" ") ||
            addition.hasPrefix(" ") ? "" : " "
        let appended = separator + addition
        let start = (currentText as NSString).length
        currentText += appended
        voiceRange = start..<(start + (appended as NSString).length)
        lastVoiceText = text
        return currentText
    }

    private func isIntact(_ range: Range<Int>) -> Bool {
        let string = currentText as NSString
        guard range.lowerBound >= 0, range.upperBound <= string.length else { return false }
        if lastVoiceText.isEmpty { return true }
        return string.substring(with: NSRange(location: range.lowerBound,
                                              length: range.upperBound - range.lowerBound)) == lastVoiceText
    }

    private func replace(_ range: Range<Int>, with text: String) -> String {
        let source = currentText as NSString
        let prefix = source.substring(to: range.lowerBound)
        let suffix = source.substring(from: range.upperBound)
        return prefix + text + suffix
    }
}

public struct MicGesturePolicy: Sendable {
    public static let lockThresholdPoints: Double = 40

    public static func shouldLock(verticalTranslation: Double) -> Bool {
        verticalTranslation <= -lockThresholdPoints
    }

    public static func progress(verticalTranslation: Double) -> Double {
        min(1, max(0, -verticalTranslation / lockThresholdPoints))
    }

    /// Release stops a hold only while still recording. A locked capture, or a
    /// release that already crossed the lock threshold, must stay active.
    public static func shouldStopOnRelease(isRecording: Bool,
                                           isLocked: Bool,
                                           didLock: Bool) -> Bool {
        isRecording && !isLocked && !didLock
    }
}
