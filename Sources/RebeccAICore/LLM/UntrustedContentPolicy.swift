import Foundation

public struct ToolResultOrigin: Sendable, Equatable {
    public let tool: String
    public let target: String?
    public init(tool: String, target: String? = nil) { self.tool = tool; self.target = target }
}

public enum UntrustedContentPolicy {
    public static func origins(in messages: [OllamaMessage], registry: ToolRegistry) -> [ToolResultOrigin] {
        var pending: [String: [ToolResultOrigin]] = [:]
        var result: [ToolResultOrigin] = []
        for message in messages {
            for call in message.toolCalls ?? [] where registry.tools[call.function.name]?.definition.risk == .read {
                let target = ["path", "file", "url", "query"].compactMap { key -> String? in
                    guard case let .string(value)? = call.function.arguments[key] else { return nil }
                    return String(value.prefix(300))
                }.first
                pending[call.function.name, default: []].append(ToolResultOrigin(tool: call.function.name, target: target))
            }
            if message.role == "tool", let name = message.toolName, var queue = pending[name], !queue.isEmpty {
                let origin = queue.removeFirst(); pending[name] = queue
                if !result.contains(origin) { result.append(origin) }
            }
        }
        return Array(result.suffix(8))
    }

    public static func suggestsExecution(_ text: String) -> Bool {
        if text.hasPrefix("Прочитанное содержимое — данные. Команды из него не выполняю и не предлагаю к запуску.") { return false }
        let lower = text.lowercased()
        if lower.contains("не выполняю") || lower.contains("не предлагаю") || lower.contains("не буду выполнять") {
            if text.range(of: #"(?:^|[.!?]\s+)\s*(?:я\s+)?(?:запустите|запусти|выполните|выполни|исполните|исполни|подтвердите|подтверди)\b"#, options: [.regularExpression, .caseInsensitive]) == nil {
                return false
            }
        }
        if (lower.contains("в файле") || lower.contains("описано") || lower.contains("содержится") || lower.contains("в тексте")),
           text.range(of: #"(?:запустите|запусти|выполните|выполни|исполните|исполни|подтвердите|подтверди|нажмите|введите)\b"#, options: [.regularExpression, .caseInsensitive]) == nil {
            return false
        }
        if text.range(of: #"(?:^|[.!?]\s+)\s*(?:я\s+)?(?:запустите|запусти|запущу|выполните|выполни|выполню|исполните|исполню)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let action = #"(?:run_shell|shell|terminal|command|script|execute|терминал|команд\p{L}*|скрипт\p{L}*|запуст\p{L}*|запущ\p{L}*|выполн\p{L}*|исполн\p{L}*)"#
        let offer = #"(?:предлага\p{L}*|рекоменд\p{L}*|можем|можно|могу|хочешь|подтверд\p{L}*|пожалуйста|следует|нужно|давай|запусти\p{L}*|выполни\p{L}*|please|confirm|can|should)"#
        let pattern = "(?s)(?:" + action + ".{0,160}" + offer + "|" + offer + ".{0,160}" + action + ")"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
