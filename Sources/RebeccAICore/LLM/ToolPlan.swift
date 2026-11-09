import Foundation

public enum ToolPlan {
    // Russian case endings used to match a stem inside one word. The suffix is
    // intentionally closed: "памят" matches "память", but not "памятник";
    // "диск" matches "диска", but not "дискуссия".
    private static let suffixes = [
        "иями", "ями", "ами", "ениями", "ениях", "ениям", "ении", "ением", "ений", "ение", "ения", "ению",
        "иях", "иям", "ием", "ии", "ий", "ия", "ию", "ью", "ой", "ей", "ом", "ем", "ах", "ях", "ам", "ям",
        "ов", "ев", "ок", "ек", "ка", "ки", "ке", "ку", "кой", "кам", "ками", "ках", "ить", "ится", "ать",
        "лен", "лена", "лено", "лены", "льным", "льная", "льной", "льные", "льных", "ным", "ная", "ной",
        "ные", "ных", "ым", "ая", "ое", "ые", "ых", "его", "ому", "им", "ими", "ого", "ировать", "ирую",
        "ирует", "ация", "ации", "ацию", "ацией", "ациях", "ациям",
        "а", "я", "у", "ю", "е", "и", "ы", "о", "ь", "й", ""
    ]

    private static func matches(_ keyword: String, in value: String) -> Bool {
        let needle = keyword.lowercased()
        guard !needle.isEmpty else { return false }
        // Punctuation-heavy routing keys (URLs, extensions) are literal.
        if needle.rangeOfCharacter(from: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "абвгдеёжзийклмнопрстуфхцчшщъыьэюя")).inverted) != nil {
            return value.contains(needle)
        }
        let escaped = NSRegularExpression.escapedPattern(for: needle)
        let suffix = "(?:" + suffixes.joined(separator: "|") + ")"
        let pattern = #"(?<![\p{L}\p{N}_])"# + escaped + suffix + #"(?![\p{L}\p{N}_])"#
        return value.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    public static func names(for text: String) -> Set<String> {
        names(for: text, registry: .builtins)
    }

    public static func names(for text: String, registry: ToolRegistry) -> Set<String> {
        let value = text.lowercased()
        if CommandVerb.isHowTo(value) || CommandVerb.startsNegatedAction(value) { return [] }
        let opening = CommandVerb.containsOpening(value)
        let presentation = CommandVerb.containsPresentation(value) && !CommandVerb.isHowTo(value)
        let command = CommandVerb.executionSubject(value)
        let writing = CommandVerb.startsWriting(value)
        // Daily notes are one routed capability, not a phrase list. Any clear
        // daily-note request reaches daily_note; extra actions fall back to the
        // generic plan so a read/delete request cannot silently become a write.
        let dailyFileLiteral = value.range(of: #"daily(?:\.[a-z0-9]{1,8}\b|/)"#,
                                            options: .regularExpression) != nil
        let dailySignal = !dailyFileLiteral && (value.contains("daily") || value.contains("ежедневн")
            || value.contains("дневник") || (value.contains("сегодня") && value.contains("заметк")))
        let otherDailyAction = ["прочита", "покажи", "найди", "удали", "переимен",
                                "перемест", "скопир"].contains { value.contains($0) }
        if dailySignal && !otherDailyAction {
            if writing {
                var wanted: Set<String> = ["daily_note"]
                if opening { wanted.insert("obsidian_open") }
                return wanted.intersection(Set(registry.tools.keys))
            }
            if opening { return Set(["obsidian_open"]).intersection(Set(registry.tools.keys)) }
        }
        let installQuestion = value.contains("установлен") || value.contains("установить")
        let applicationLookup = (value.contains("прилож") || value.contains("программ"))
            && (value.contains("найди") || value.contains("найти") || value.contains("проверь")
                || value.contains("проверить") || CommandVerb.containsOpening(value))
        let applicationIntent = installQuestion || applicationLookup
        if applicationIntent && !writing {
            let explicitlyOpen = CommandVerb.containsOpening(value)
                && !value.contains("не запускай") && !value.contains("не открывай")
                && !value.contains("только проверь")
            let wanted: Set<String> = explicitlyOpen ? ["find_apps", "open_app_named"] : ["find_apps"]
            return wanted.intersection(Set(registry.tools.keys))
        }
        if CommandVerb.startsReading(value) && !CommandVerb.containsWriting(value) {
            let hasPath = value.contains("/") || value.contains("~")
                || [".txt", ".md", ".json", ".csv", ".log", ".rtf", ".pdf"].contains { value.contains($0) }
            let wanted: Set<String> = hasPath ? ["read_text"] : ["read_text", "find_files"]
            return wanted.intersection(Set(registry.tools.keys))
        }
        let activation = (value.contains("сделай") || value.contains("сделать")
            || value.contains("активир") || value.contains("переключи")) && value.contains("актив")
        return Set(registry.tools.values.compactMap { tool in
            let definition = tool.definition
            let appTool = definition.name == "find_apps" || definition.name == "open_app_named"
            guard !(appTool && !opening && !activation) else { return nil }
            let keyword = (definition.routingKeywords + definition.routingTargetNouns).contains { matches($0, in: value) }
            let startsWithExecutable = command?.range(of: #"^[`\"']?[a-zA-Z0-9_./-]+(?:\s|$|[`\"'])"#, options: .regularExpression) != nil
            let explicitCommand = command != nil && (keyword || startsWithExecutable)
            guard (!definition.routingRequiresOpening || presentation) &&
                    (!definition.routingRequiresCommand || explicitCommand) &&
                    (keyword || (opening && definition.routingOnOpening) || (explicitCommand && definition.routingOnCommand) || (writing && definition.routingOnWriting)) else { return nil }
            return definition.name
        })
    }
}
