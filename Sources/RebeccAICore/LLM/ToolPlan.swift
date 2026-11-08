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
        if CommandVerb.startsReading(value) && !CommandVerb.containsWriting(value) {
            let hasPath = value.contains("/") || value.contains("~")
                || [".txt", ".md", ".json", ".csv", ".log", ".rtf", ".pdf"].contains { value.contains($0) }
            let wanted: Set<String> = hasPath ? ["read_text"] : ["read_text", "find_files"]
            return wanted.intersection(Set(registry.tools.keys))
        }
        return Set(registry.tools.values.compactMap { tool in
            let definition = tool.definition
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
