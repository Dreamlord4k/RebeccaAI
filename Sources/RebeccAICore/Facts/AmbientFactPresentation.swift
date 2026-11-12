import Foundation

public enum AmbientFactPresentation {
    /// Compact second line for the speech bubble.
    public static func bubbleDetail(_ fact: AmbientFact) -> String {
        "Источник: \(fact.source) · проверено \(fact.checked)"
    }

    /// Full text shown in the existing chat after a click. It is display-only:
    /// the fact is not added to the model history or the archive.
    public static func chatText(_ fact: AmbientFact) -> String {
        var text = "\(fact.text)\n\nИсточник: \(fact.source)"
        if let sourceURL = fact.sourceURL { text += "\n\(sourceURL)" }
        text += " · проверено \(fact.checked)"
        return text
    }
}

/// One line per fact per chat session; a repeated click is a no-op.
public struct AmbientFactChatLog: Sendable {
    private var shown: Set<String> = []

    public init() {}

    public mutating func consume(_ fact: AmbientFact) -> String? {
        guard shown.insert(fact.id).inserted else { return nil }
        return AmbientFactPresentation.chatText(fact)
    }

    public func contains(_ id: String) -> Bool { shown.contains(id) }
}
