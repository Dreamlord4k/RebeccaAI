import Foundation

/// Some local models put one function call into `content` instead of the
/// structured `tool_calls` field. This parser accepts only a complete,
/// unambiguous `name(key=value, ...)` expression whose arguments pass the same
/// schema validation as a normal call. It does not evaluate code and does not
/// use a permissive regex to recover fragments from prose.
enum RawToolCallParse: Equatable {
    case none
    case invalid
    case call(OllamaToolCall)
}

enum RawToolCallParser {
    static func parse(_ content: String, registry: ToolRegistry) -> RawToolCallParse {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }
        if trimmed.contains("<tool_call|>") { return .invalid }
        if trimmed.contains("\n") || trimmed.contains("\r") {
            return looksLikeCall(trimmed) ? .invalid : .none
        }
        let chars = Array(trimmed)
        guard let open = chars.firstIndex(of: "("), open > 0 else {
            return looksLikeCall(trimmed) ? .invalid : .none
        }
        let name = String(chars[..<open])
        guard isName(name), registry.tools[name] != nil else {
            return looksLikeCall(trimmed) ? .invalid : .none
        }

        var index = chars.index(after: open)
        var arguments: [String: ToolValue] = [:]
        skipSpaces(chars, &index)
        if index < chars.count, chars[index] == ")" {
            index = chars.index(after: index)
            return finish(chars, index: index, name: name, arguments: arguments, registry: registry)
        }
        while true {
            guard index < chars.count, isKeyStart(chars[index]) else { return .invalid }
            let keyStart = index
            index = chars.index(after: index)
            while index < chars.count, isKeyPart(chars[index]) { index = chars.index(after: index) }
            let key = String(chars[keyStart..<index])
            guard arguments[key] == nil else { return .invalid }
            skipSpaces(chars, &index)
            guard index < chars.count, chars[index] == "=" else { return .invalid }
            index = chars.index(after: index)
            skipSpaces(chars, &index)
            guard let value = parseValue(chars, &index) else { return .invalid }
            guard value != .null else { return .invalid }
            arguments[key] = value
            skipSpaces(chars, &index)
            guard index < chars.count else { return .invalid }
            if chars[index] == ")" {
                index = chars.index(after: index)
                return finish(chars, index: index, name: name, arguments: arguments, registry: registry)
            }
            guard chars[index] == "," else { return .invalid }
            index = chars.index(after: index)
            skipSpaces(chars, &index)
            guard index < chars.count, chars[index] != ")" else { return .invalid }
        }
    }

    private static func finish(_ chars: [Character], index: Int, name: String,
                               arguments: [String: ToolValue], registry: ToolRegistry) -> RawToolCallParse {
        var tail = index
        skipSpaces(chars, &tail)
        guard tail == chars.count, let tool = registry.tools[name] else { return .invalid }
        do {
            _ = try tool.definition.validate(arguments)
        } catch {
            return .invalid
        }
        return .call(OllamaToolCall(id: UUID().uuidString,
                                    function: .init(name: name, arguments: arguments)))
    }

    private static func parseValue(_ chars: [Character], _ index: inout Int) -> ToolValue? {
        guard index < chars.count else { return nil }
        let start = index
        if chars[index] == "\"" {
            index = chars.index(after: index)
            var escaped = false
            while index < chars.count {
                let character = chars[index]
                if escaped {
                    if character == "\n" || character == "\r" { return nil }
                    escaped = false
                    index = chars.index(after: index)
                    continue
                }
                if character == "\\" {
                    escaped = true
                    index = chars.index(after: index)
                    continue
                }
                if character == "\"" {
                    index = chars.index(after: index)
                    let data = Data(String(chars[start..<index]).utf8)
                    return try? JSONDecoder().decode(ToolValue.self, from: data)
                }
                if character == "\n" || character == "\r" { return nil }
                index = chars.index(after: index)
            }
            return nil
        }
        if chars[index] == "[" || chars[index] == "{" { return nil }
        while index < chars.count, chars[index] != ",", chars[index] != ")" {
            if chars[index] == "\n" || chars[index] == "\r" { return nil }
            index = chars.index(after: index)
        }
        let token = String(chars[start..<index]).trimmingCharacters(in: .whitespaces)
        guard !token.isEmpty, !token.hasPrefix("["), !token.hasPrefix("{") else { return nil }
        return try? JSONDecoder().decode(ToolValue.self, from: Data(token.utf8))
    }

    private static func skipSpaces(_ chars: [Character], _ index: inout Int) {
        while index < chars.count, chars[index] == " " || chars[index] == "\t" {
            index = chars.index(after: index)
        }
    }

    private static func isName(_ text: String) -> Bool {
        guard let first = text.first, first.isLowercase, first.isASCII else { return false }
        return text.count <= 64 && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    private static func isKeyStart(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character == "_")
    }

    private static func isKeyPart(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "_")
    }

    /// A malformed expression that still starts like a function call is not
    /// converted into an ordinary successful answer.
    private static func looksLikeCall(_ text: String) -> Bool {
        guard let open = text.firstIndex(of: "(") else { return false }
        let prefix = text[text.startIndex..<open]
        return isName(String(prefix))
    }
}
