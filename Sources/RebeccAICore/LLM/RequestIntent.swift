import Foundation

/// The explicit selection always wins over automatic routing.
public enum RequestIntent: Sendable, Equatable {
    case question, conversation, action, unclear

    public static func classify(_ text: String, selection: RequestIntent? = nil) -> RequestIntent {
        if let selection { return selection }
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // "Как открыть файл?" and "Покажи, как открыть файл" ask for an explanation,
        // not for an action. They still use the conversational profile without tools.
        if CommandVerb.isHowTo(input) { return .question }
        if CommandVerb.startsNegatedAction(input) { return .conversation }
        if !ReminderIntent.parse(input).isEmpty || ReminderIntent.hasAnyActionVerb(input) {
            return .action
        }
        if !TaskIntent.parse(input).isEmpty || TaskIntent.hasAnyActionVerb(input) {
            return .action
        }
        if CommandVerb.startsAction(input) { return .action }
        let afterRoleExit = input.replacingOccurrences(of: #"^(хватит игры|выходим из роли|вернёмся к делу)[\s,;.!:]+"#, with: "", options: .regularExpression)
        if afterRoleExit != input && CommandVerb.startsAction(afterRoleExit) { return .action }
        if input.range(of: #"^(установлен|установлена|установлено|установлены)\b"#, options: .regularExpression) != nil {
            return .question
        }
        if input.hasSuffix("?") || input.range(of: #"^(кто|что|как|почему|зачем|где|когда|какой|какая|какие|сколько|ли|есть ли)\b"#, options: .regularExpression) != nil {
            return .question
        }
        if CommandVerb.containsAmbiguousAction(input) {
            return .unclear
        }
        // A concrete target or an explicit desired-state construction is not
        // ordinary conversation. It enters the semantic route, where the model
        // may act, answer or ask; it does not receive authority by itself.
        let request = UserRequestContext(text: text)
        if !request.filePaths.isEmpty || !request.directoryPaths.isEmpty
            || !request.urls.isEmpty || request.desiredState {
            return .unclear
        }
        return .conversation
    }

    public static func requiresLocalRead(_ text: String) -> Bool {
        let value = text.lowercased()
        let localRead = [
            "памят", "оперативн", "озу", "диск", "свободн", "батаре", "заряд", "аккумулятор",
            "файл", "папк", "каталог", "загрузк", "процесс", "нагруз", "температур", "cpu", "ram",
            "установлен", "прилож", "программ", "места"
        ]
        return localRead.contains { value.contains($0) }
    }
}
