import Foundation

/// The explicit selection always wins over automatic routing.
public enum RequestIntent: Sendable, Equatable {
    case question, conversation, action, unclear

    public static func classify(_ text: String, selection: RequestIntent? = nil) -> RequestIntent {
        if let selection { return selection }
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if CommandVerb.startsAction(input) { return .action }
        let afterRoleExit = input.replacingOccurrences(of: #"^(хватит игры|выходим из роли|вернёмся к делу)[\s,;.!:]+"#, with: "", options: .regularExpression)
        if afterRoleExit != input && CommandVerb.startsAction(afterRoleExit) { return .action }
        if input.hasSuffix("?") || input.range(of: #"^(кто|что|как|почему|зачем|где|когда|какой|какая|какие|сколько|ли|есть ли)\b"#, options: .regularExpression) != nil {
            return .question
        }
        if CommandVerb.containsAmbiguousAction(input) {
            return .unclear
        }
        return .conversation
    }

    public static func requiresLocalRead(_ text: String) -> Bool {
        let value = text.lowercased()
        return ["процесс", "нагрузк", "использовани памяти", "свободно памяти", "свободного места", "уровень батареи", "установлен"].contains { value.contains($0) }
    }
}
