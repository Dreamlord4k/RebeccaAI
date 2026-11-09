import Foundation

/// Detects a model claiming a completed computer action. It is only used to reject
/// such a claim when no tool result backs it; it never authorizes an action.
public enum ActionClaimPolicy {
    private static let actionVerbs = [
        "записала", "записал", "открыла", "открыл", "создала", "создал",
        "сохранила", "сохранил", "передала", "передал", "запустила", "запустил",
        "выполнила", "выполнил", "нашла", "нашёл", "удалила", "удалил",
        "добавила", "добавил", "изменила", "изменил", "переписала", "переписал",
        "заменила", "заменил", "обновила", "обновил", "дописала", "дописал",
        "поправила", "поправил", "вставила", "вставил", "скопировала", "скопировал",
        "проверила", "проверил",
        "создавала", "открывала", "записывала", "сохраняла", "передавала",
        "запускала", "выполняла", "находила", "удаляла", "добавляла", "изменяла",
        "переписывала", "заменяла", "обновляла", "дописывала", "поправляла",
        "вставляла", "копировала", "проверяла",
        "создан", "создана", "создано", "созданы",
        "открыт", "открыта", "открыто", "открыты",
        "сохранён", "сохранена", "сохранено", "сохранены",
        "записан", "записана", "записано", "записаны",
        "удалён", "удалена", "удалено", "удалены",
        "изменён", "изменена", "изменено", "изменены",
        "заменён", "заменена", "заменено", "заменены",
        "обновлён", "обновлена", "обновлено", "обновлены",
        "добавлен", "добавлена", "добавлено", "добавлены",
        "скопирован", "скопирована", "скопировано", "скопированы",
        "проверен", "проверена", "проверено", "проверены",
        "выполнен", "выполнена", "выполнено", "выполнены",
        "запущен", "запущена", "запущено", "запущены",
        "передан", "передана", "передано", "переданы",
        "найден", "найдена", "найдено", "найдены",
        "вставлен", "вставлена", "вставлено", "вставлены",
        "переписан", "переписана", "переписано", "переписаны",
        "дописан", "дописана", "дописано", "дописаны",
        "поправлен", "поправлена", "поправлено", "поправлены",
    ]

    private static let completionWords = ["готово", "выполнено", "сделано"]
    private static let clauseBoundaries: Set<Character> = [".", "!", "?", ";", ",", "\n"]
    private static let conjunctionBoundaries = [" но ", " а ", " однако ", " зато "]
    private static let negationTokens: Set<String> = ["не", "нет", "нельзя"]
    private static let negationPhrases = [
        "не удалось", "не смог", "не смогла", "не получилось", "не удается",
        "не удаётся", "не могу", "не может", "не был", "не была", "не было",
    ]

    public static func claimsPerformed(_ text: String) -> Bool {
        let value = text.lowercased()
        for verb in actionVerbs where hasUnnegatedOccurrence(verb, in: value) {
            return true
        }
        for word in completionWords where hasUnnegatedOccurrence(word, in: value) {
            return true
        }
        return false
    }

    private static func hasUnnegatedOccurrence(_ needle: String, in text: String) -> Bool {
        var searchStart = text.startIndex
        while let range = text.range(of: needle, range: searchStart..<text.endIndex) {
            if !isNegated(text, before: range.lowerBound) { return true }
            searchStart = range.upperBound
        }
        return false
    }

    private static func isNegated(_ text: String, before index: String.Index) -> Bool {
        let prefix = text[text.startIndex..<index]
        let boundary = prefix.lastIndex(where: { clauseBoundaries.contains($0) })
        var clauseStart = boundary.map { prefix.index(after: $0) } ?? prefix.startIndex
        for marker in conjunctionBoundaries {
            if let range = prefix.range(of: marker, options: [.backwards], range: clauseStart..<prefix.endIndex) {
                clauseStart = range.upperBound
            }
        }
        var clause = String(prefix[clauseStart...]).lowercased()
        clause = clause.replacingOccurrences(of: "не только", with: "")
        if negationPhrases.contains(where: { clause.contains($0) }) { return true }
        let tokens = clause.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return tokens.contains { negationTokens.contains(String($0)) }
    }
}
