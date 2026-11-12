import Foundation

public enum TaskAction: String, Codable, Sendable, CaseIterable {
    case add, list, complete, uncomplete, move
}

public enum TaskIntent {
    private static let taskNoun = #"(?i)(?<![\p{L}\p{N}_])задач[\p{L}]*|список\s+задач|to-?do"#
    private static let addVerb = #"(?i)(?<![\p{L}\p{N}_])(?:добавь|добавьте|создай|создайте|поставь|поставьте|запиши|запишите)(?![\p{L}\p{N}_])"#
    private static let listDeclaration = #"(?i)(?<![\p{L}\p{N}_])вот\s+список\s+задач(?![\p{L}\p{N}_])"#
    private static let listVerb = #"(?i)(?<![\p{L}\p{N}_])(?:покажи|какие|список|что|есть\s+ли)[^\n]{0,80}(?:задач|to-?do)|(?:задач|to-?do)[^\n]{0,40}(?:покажи|список|какие)"#
    private static let completeVerb = #"(?i)(?<![\p{L}\p{N}_])(?:отметь|отметить|выполнено|выполнил|сделал|галочк[\p{L}]*)(?![\p{L}\p{N}_])"#
    private static let uncompleteVerb = #"(?i)(?:сними|убери)\s+галочк[\p{L}]*|не\s+выполнено"#
    private static let moveVerb = #"(?i)(?<![\p{L}\p{N}_])(?:перенеси|перенести|сдвинь)(?![\p{L}\p{N}_])"#

    public static func parse(_ text: String) -> Set<TaskAction> {
        let visible = ToolAuthorization.maskQuotes(text)
        let lower = visible.lowercased()
        guard !CommandVerb.isHowTo(lower), !CommandVerb.startsNegatedAction(lower) else { return [] }
        let noun = has(taskNoun, in: visible)
        let fileWrite = lower.contains("файл") || lower.contains("файла") || lower.contains("файле")
        var actions: Set<TaskAction> = []
        if !fileWrite, noun,
           has(addVerb, in: visible) || has(listDeclaration, in: visible) {
            actions.insert(.add)
        }
        if has(listVerb, in: visible) { actions.insert(.list) }
        if !fileWrite, has(completeVerb, in: visible), noun { actions.insert(.complete) }
        if !fileWrite, has(uncompleteVerb, in: visible), noun { actions.insert(.uncomplete) }
        if !fileWrite, has(moveVerb, in: visible), noun { actions.insert(.move) }
        return actions
    }

    public static func hasActionVerb(_ text: String, _ action: TaskAction) -> Bool {
        let visible = ToolAuthorization.maskQuotes(text)
        let lower = visible.lowercased()
        guard !CommandVerb.isHowTo(lower), !CommandVerb.startsNegatedAction(lower) else { return false }
        switch action {
        case .add:
            let lower = visible.lowercased()
            let fileWrite = lower.contains("файл") || lower.contains("файла") || lower.contains("файле")
            return !fileWrite && (has(addVerb, in: visible) || has(listDeclaration, in: visible))
        case .list: return has(listVerb, in: visible)
        case .complete: return has(completeVerb, in: visible)
        case .uncomplete: return has(uncompleteVerb, in: visible)
        case .move: return has(moveVerb, in: visible)
        }
    }

    public static func hasAnyActionVerb(_ text: String) -> Bool {
        TaskAction.allCases.contains { hasActionVerb(text, $0) }
    }

    private static func has(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
