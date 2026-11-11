import Foundation

public enum CommandVerb {
    private static let opening = ["открой", "открыть", "запусти", "запустить", "включи", "включить", "переключись", "переключиться"]
    private static let writing = ["создай", "создать", "запиши", "записать", "измени", "изменить", "добавь", "добавить", "исправь", "исправить",
                                  "перепиши", "переписать", "замени", "заменить", "обнови", "обновить", "допиши", "дописать",
                                  "поправь", "поправить", "вставь", "вставить"]
    private static let execution = ["выполни", "выполнить"]
    private static let reading = ["прочитай", "прочитать", "прочти", "read"]
    private static let presentation = ["покажи", "показать"]
    private static let other = ["найди", "найти", "прочитай", "прочитать", "проверь", "проверить", "удали", "удалить", "сохрани", "сохранить", "запомни", "запомнить", "сделай", "нарисуй", "нарисовать"]
    // Math requests are actions, not small talk. Without these verbs a clear
    // "посчитай/реши/упрости" request would not expose the math tool at all.
    private static let math = ["посчитай", "посчитать", "вычисли", "вычислить", "реши", "решить",
                               "упрости", "упростить", "разложи", "разложить", "раскрой", "раскрыть",
                               "факторизуй", "факторизовать", "продифференцируй", "дифференцируй",
                               "интегрируй", "проинтегрируй", "транспонируй", "умножь", "перемножь",
                               "вырази", "выразить"]
    private static let polite = #"^(?:(?:пожалуйста|можешь|можно)[\s,]+)*"#
    private static let howToStarters = [
        "как ", "каким образом ", "что нужно, чтобы ", "что нужно чтобы ",
        "расскажи, как ", "расскажи как ", "объясни, как ", "объясни как ",
        "подскажи, как ", "подскажи как ", "покажи, как ", "покажи как ",
        "опиши, как ", "опиши как ", "что такое ", "чем отличается "
    ]
    private static let negation = #"^(?:не|нет)[\s,]+(?:(?:надо|нужно|стоит|хочу|нужно чтобы)\s+)?(?:(?:ты|вы)\s+)?"#
    private static let negatedStems = ["откр", "запуст", "включ", "переключ", "созда", "создава", "запис", "записыва",
                                       "измен", "добавл", "исправл", "перепис", "замен", "обновл", "допиш", "дописыва",
                                       "поправл", "вставл", "выполн", "показ", "найд", "прочит", "провер", "удал", "сохран"]

    private static func alternatives(_ verbs: [String]) -> String { "(?:" + verbs.joined(separator: "|") + ")" }
    private static func has(_ text: String, verbs: [String]) -> Bool {
        let pattern = #"(?<![\p{L}\p{N}_])"# + alternatives(verbs) + #"(?![\p{L}\p{N}_])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// Ordered action-verb matches used to bind paths to their own request clause.
    static func actionRanges(in text: String) -> [NSRange] {
        ranges(for: opening + writing + execution + presentation + other + math, in: text)
    }
    static func openingRanges(in text: String) -> [NSRange] {
        ranges(for: opening, in: text)
    }
    private static func ranges(for verbs: [String], in text: String) -> [NSRange] {
        let pattern = #"(?<![\p{L}\p{N}_])"# + alternatives(verbs) + #"(?![\p{L}\p{N}_])"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range)
    }
    public static func isHowTo(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // "Как насчёт ..." is a request, not an explanation of a procedure.
        if value.hasPrefix("как насчёт") || value.hasPrefix("как насчет") { return false }
        return howToStarters.contains { value.hasPrefix($0) }
    }
    public static func startsNegatedAction(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let verbs = negation + "(?:" + negatedStems.joined(separator: "|") + #")[\p{L}]*"#
        return value.range(of: verbs, options: [.regularExpression, .caseInsensitive]) != nil
    }
    public static func startsAction(_ text: String) -> Bool {
        guard !isHowTo(text), !startsNegatedAction(text) else { return false }
        let pattern = polite + alternatives(opening + writing + execution + presentation + other + math) + #"(?![\p{L}\p{N}_])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    public static func containsAmbiguousAction(_ text: String) -> Bool {
        let clauses = text.components(separatedBy: CharacterSet(charactersIn: ",;.!?\n"))
        return clauses.contains { clause in
            let value = clause.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !startsNegatedAction(value) && has(value, verbs: opening + writing + execution)
        }
    }
    public static func containsOpening(_ text: String) -> Bool { has(text, verbs: opening) }
    public static func containsPresentation(_ text: String) -> Bool { has(text, verbs: opening + presentation) }
    public static func containsWriting(_ text: String) -> Bool {
        guard !isHowTo(text), !startsNegatedAction(text) else { return false }
        return has(text, verbs: writing)
    }
    public static func startsReading(_ text: String) -> Bool {
        guard !isHowTo(text), !startsNegatedAction(text) else { return false }
        let pattern = polite + alternatives(reading) + #"(?![\p{L}\p{N}_])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    public static func startsWriting(_ text: String) -> Bool {
        guard !isHowTo(text), !startsNegatedAction(text) else { return false }
        let pattern = polite + alternatives(writing) + #"(?![\p{L}\p{N}_])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    public static func executionSubject(_ text: String) -> String? {
        guard !isHowTo(text), !startsNegatedAction(text) else { return nil }
        let pattern = polite + alternatives(execution) + #"(?:\s+|$)"#
        guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public static func explicitShellCommand(_ text: String) -> String? {
        if let range = text.range(of: #"`([^`\n]+)`"#, options: .regularExpression) {
            let command = String(text[range].dropFirst().dropLast())
            guard !command.isEmpty, command.count <= 2000,
                  !command.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
            return command
        }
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
