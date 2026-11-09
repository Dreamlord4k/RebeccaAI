import Foundation

public enum SelectionSource: String, Codable, Sendable {
    /// AX is the only accepted source. Cmd+C is not used: it cannot prove which
    /// text/writer produced the new pasteboard value.
    case accessibility
}

public struct SelectionSnapshot: Equatable, Sendable {
    public let text: String
    public let source: SelectionSource
    public let appName: String
    public let bundleID: String
    public let capturedAt: Date

    public init(text: String, source: SelectionSource, appName: String,
                bundleID: String, capturedAt: Date = Date()) {
        self.text = text
        self.source = source
        self.appName = appName
        self.bundleID = bundleID
        self.capturedAt = capturedAt
    }
}

public enum SelectionCaptureFailure: Error, Equatable, Sendable, LocalizedError {
    case accessibilityDenied
    case ownApplication
    case noSelection
    case secureInput
    case protectedField
    case focusChanged
    case fallbackDisabled
    case unavailable(String)

    public var errorDescription: String? { shortMessage }

    /// Short, user-facing explanation for the bubble. Distinct causes stay
    /// distinct so offline/busy/timeout/long input are never conflated.
    public var shortMessage: String {
        switch self {
        case .accessibilityDenied:
            return "Нужно разрешение Accessibility для чтения выделения."
        case .ownApplication:
            return "Выделите текст в другом приложении, а не в RebeccAI."
        case .noSelection:
            return "Нет выделенного текста."
        case .secureInput:
            return "Ввод защищён (Secure Input); копирование отменено."
        case .protectedField:
            return "Защищённое поле: текст не читается."
        case .focusChanged:
            return "Фокус сменился; выделение не читалось."
        case .fallbackDisabled:
            return "AX не отдал текст выделения. Copy-fallback отключён: нельзя доказать, что скопирован именно выделенный текст."
        case .unavailable(let reason):
            return "Не удалось прочитать выделение: \(reason)"
        }
    }
}

public enum SelectionText {
    /// Selection is data, not instructions. Normalisation only removes CRLF and
    /// outer whitespace; internal structure and code are preserved.
    public static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
