import Foundation

public enum SelectionSource: String, Codable, Sendable {
    case accessibility
    case copyFallback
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
    case clipboardTooLarge
    case clipboardUnreadable
    case copyTimeout
    case copyRace
    case notText(String)
    case lengthMismatch(expected: Int, actual: Int)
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
        case .clipboardTooLarge:
            return "Буфер обмена слишком большой для безопасного восстановления."
        case .clipboardUnreadable:
            return "Буфер обмена нельзя сохранить целиком."
        case .copyTimeout:
            return "Выделение не скопировалось за 300 мс."
        case .copyRace:
            return "Буфер изменился во время копирования; текст не переведён."
        case .notText(let type):
            return "Скопирован не текст (\(type))."
        case .lengthMismatch(let expected, let actual):
            return "Копия не совпала с выделением (\(actual) вместо \(expected))."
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
