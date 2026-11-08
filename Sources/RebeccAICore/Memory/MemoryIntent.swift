import Foundation

/// Recognizes only direct, unquoted commands in the current user message.
/// This is a conservative authorization boundary, not an LLM classifier.
public enum MemoryIntent: Equatable, Sendable {
    case remember(String)
    case rememberTopic(topic: String, text: String)
    case rememberPreference(String)
    case clarifyTopic
    case clarifyPreference
    case address(String)
    case show
    case forget(String)
    case change(old: String, new: String)
    case clear
    case editRecord(id: UUID, revision: Int, text: String, scope: MemoryScope)
    case forgetRecord(id: UUID, revision: Int)
    case setEnabled(Bool, revision: Int)

    public static func parse(_ message: String) -> MemoryIntent? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isNewline) else { return nil }
        let lower = text.lowercased()
        if ["покажи сохранённое", "покажи сохраненное", "покажи память", "что ты запомнила", "что ты помнишь", "что ты обо мне помнишь"].contains(lower.trimmingCharacters(in: CharacterSet(charactersIn: "?!. "))) { return .show }
        if ["забудь всё", "забудь все", "очисти память"].contains(lower.trimmingCharacters(in: CharacterSet(charactersIn: "!. "))) { return .clear }
        if lower.hasPrefix("измени "), let range = text.range(of: " на ", options: .caseInsensitive),
           range.lowerBound > text.index(text.startIndex, offsetBy: 7) {
            let old = String(text[text.index(text.startIndex, offsetBy: 7)..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let new = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !old.isEmpty && !new.isEmpty { return .change(old: old, new: new) }
        }
        for prefix in ["запомни по теме ", "запомни для темы "] where lower.hasPrefix(prefix) {
            let start = text.index(text.startIndex, offsetBy: prefix.count)
            guard let colon = text[start...].firstIndex(of: ":") else { return .clarifyTopic }
            let topic = String(text[start..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !topic.isEmpty && !value.isEmpty else { return .clarifyTopic }
            return .rememberTopic(topic: topic, text: value)
        }
        let preferencePrefix = "запомни предпочтение:"
        if lower.hasPrefix(preferencePrefix) {
            let value = String(text.dropFirst(preferencePrefix.count)).trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? .clarifyPreference : .rememberPreference(value)
        }
        let forms: [(String, (String) -> MemoryIntent)] = [
            ("запомни", MemoryIntent.remember),
            ("теперь называй меня", MemoryIntent.address),
            ("называй меня", MemoryIntent.address),
            ("забудь", MemoryIntent.forget),
        ]
        for (prefix, create) in forms where lower.hasPrefix(prefix) {
            let boundary = text.index(text.startIndex, offsetBy: prefix.count)
            guard boundary < text.endIndex, text[boundary].isWhitespace || text[boundary] == "," || text[boundary] == ":" else { continue }
            let payload = String(text[boundary...]).trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",:")))
            guard !payload.isEmpty else { return nil }
            return create(payload)
        }
        return nil
    }
}
