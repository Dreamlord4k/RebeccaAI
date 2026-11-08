import Foundation

public enum SelectionBubbleFormat {
    public static let longTranslationThreshold = 260
    public static let previewLimit = 600

    public static func timerSeconds(for text: String) -> Double {
        min(30, max(10, 10 + Double(text.count) / 80))
    }

    public static func sourceCode(for target: TranslationTarget) -> String {
        target == .russian ? "EN" : "RU"
    }

    public static func detail(for result: SelectionTranslation) -> String {
        let direction = "\(sourceCode(for: result.target)) → \(result.target.shortCode)"
        if result.text.count > longTranslationThreshold {
            return "\(direction) · Полностью в чате"
        }
        return "\(direction) · Клик — открыть в чате"
    }

    public static func preview(_ text: String, limit: Int = previewLimit) -> String {
        String(text.prefix(limit)) + (text.count > limit ? "…" : "")
    }
}
