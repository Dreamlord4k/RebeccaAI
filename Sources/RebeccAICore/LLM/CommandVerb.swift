import Foundation

public enum CommandVerb {
    private static let opening = ["открой", "открыть", "запусти", "запустить"]
    private static let writing = ["создай", "создать", "запиши", "записать", "измени", "изменить", "добавь", "добавить", "исправь", "исправить"]
    private static let execution = ["выполни", "выполнить"]
    private static let presentation = ["покажи", "показать"]
    private static let other = ["найди", "найти", "прочитай", "прочитать", "проверь", "проверить", "удали", "удалить", "сохрани", "сохранить", "запомни", "запомнить", "сделай", "нарисуй", "нарисовать"]
    private static let polite = #"^(?:(?:пожалуйста|можешь|можно)[\s,]+)*"#

    private static func alternatives(_ verbs: [String]) -> String { "(?:" + verbs.joined(separator: "|") + ")" }
    private static func has(_ text: String, verbs: [String]) -> Bool {
        let pattern = #"(?<![\p{L}\p{N}_])"# + alternatives(verbs) + #"(?![\p{L}\p{N}_])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    public static func startsAction(_ text: String) -> Bool {
        let pattern = polite + alternatives(opening + writing + execution + presentation + other) + #"(?![\p{L}\p{N}_])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    public static func containsAmbiguousAction(_ text: String) -> Bool { has(text, verbs: opening + writing + execution) }
    public static func containsOpening(_ text: String) -> Bool { has(text, verbs: opening) }
    public static func containsPresentation(_ text: String) -> Bool { has(text, verbs: opening + presentation) }
    public static func startsWriting(_ text: String) -> Bool {
        let pattern = polite + alternatives(writing) + #"(?![\p{L}\p{N}_])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    public static func executionSubject(_ text: String) -> String? {
        let pattern = polite + alternatives(execution) + #"(?:\s+|$)"#
        guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public static func explicitShellCommand(_ text: String) -> String? {
        guard var subject = executionSubject(text), !subject.isEmpty, subject.count <= 2000,
              !subject.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        let annotation = #"[,;]\s*(?:(?:затем|потом)\s+)?(?:отмена|отмени|отменить|разрешаю|разрешить|подтверждаю|подтвердить)\b.*$"#
        if let range = subject.range(of: annotation, options: [.regularExpression, .caseInsensitive]) {
            let command = String(subject[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            guard command.range(of: #"^[a-zA-Z0-9_./~ -]+$"#, options: .regularExpression) != nil else { return nil }
            subject = command
        }
        guard subject.range(of: #"^[a-zA-Z0-9_./~-]+(?:\s|$)"#, options: .regularExpression) != nil,
              subject.range(of: #"[\p{Cyrillic}]"#, options: .regularExpression) == nil else { return nil }
        return subject
    }
    public static func openingSubject(_ text: String) -> String? {
        let pattern = polite + alternatives(opening) + #"(?:\s+|$)"#
        guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    public static func openingSubjectAfterRememberChoice(_ text: String) -> String? {
        let prefix = polite + #"(?:запомни|запомнить)\s+выбор\s*[,;]\s*(?:затем|потом)\s+(?:(?:снова|ещё\s+раз|еще\s+раз)\s+)?"#
        let pattern = prefix + alternatives(opening) + #"(?:\s+|$)"#
        guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let subject = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return subject.isEmpty ? nil : subject
    }
}
