import Foundation

/// Explicit reminder vocabulary. It is a Core intent parser for authorization,
/// not a UI dispatcher and not a replacement for the model's semantic choice.
public enum ReminderAction: String, Codable, Sendable, CaseIterable {
    case create, list, update, complete, cancel, snooze
}

public enum ReminderIntent {
    private static let noun = #"(?i)(?<![\p{L}\p{N}_])(?:напомн[\p{L}]*|напомин[\p{L}]*|дедлайн[\p{L}]*|срок[\p{L}]*|встреч[\p{L}]*|событи[\p{L}]*|календар[\p{L}]*|архив[\p{L}]*)(?![\p{L}\p{N}_])"#
    private static let createVerb = #"(?i)(?<![\p{L}\p{N}_])(?:напомн[\p{L}]*|запланиру[\p{L}]*)|\b(?:поставь|создай|добавь|назначь)[^\n]{0,60}(?:напомин|дедлайн|встреч|событи|календар)"#
    private static let listVerb = #"(?i)(?<![\p{L}\p{N}_])(?:покажи|список|какие|что|есть\s+ли)[^\n]{0,80}(?:напомин|дедлайн|встреч|событи|календар|архив)|(?:напомин|дедлайн|встреч|событи|архив)[^\n]{0,40}(?:какие|список|покажи)"#
    private static let updateVerb = #"(?i)(?<![\p{L}\p{N}_])(?:перенеси|перенесите|сдвинь|измени|обнови|переименуй|поменяй)(?![\p{L}\p{N}_])"#
    private static let completeVerb = #"(?i)(?<![\p{L}\p{N}_])(?:отметь|заверши|выполни|готово|выполнен[\p{L}]*|сделал[\p{L}]*|сделано)(?![\p{L}\p{N}_])"#
    private static let cancelVerb = #"(?i)(?<![\p{L}\p{N}_])(?:отмени|убери|удали)(?![\p{L}\p{N}_])"#
    private static let snoozeVerb = #"(?i)(?<![\p{L}\p{N}_])(?:отложи|отложить|напомни\s+через|напомни\s+позже|перенеси\s+показ)(?![\p{L}\p{N}_])"#

    public static func parse(_ text: String) -> Set<ReminderAction> {
        let visible = ToolAuthorization.maskQuotes(text)
        let lower = visible.lowercased()
        guard !CommandVerb.isHowTo(lower), !CommandVerb.startsNegatedAction(lower) else { return [] }
        let hasNoun = has(noun, in: visible)
        var actions: Set<ReminderAction> = []
        if has(createVerb, in: visible) { actions.insert(.create) }
        if has(listVerb, in: visible) { actions.insert(.list) }
        if has(updateVerb, in: visible), hasNoun { actions.insert(.update) }
        if has(completeVerb, in: visible),
           hasNoun || lower.contains("отметь") || lower.contains("выполн") {
            actions.insert(.complete)
        }
        if has(cancelVerb, in: visible), hasNoun { actions.insert(.cancel) }
        if has(snoozeVerb, in: visible),
           hasNoun || lower.contains("отложи") || lower.contains("напомни через") {
            actions.insert(.snooze)
        }
        return actions
    }

    public static func hasActionVerb(_ text: String, _ action: ReminderAction) -> Bool {
        let visible = ToolAuthorization.maskQuotes(text)
        let lower = visible.lowercased()
        guard !CommandVerb.isHowTo(lower), !CommandVerb.startsNegatedAction(lower) else { return false }
        switch action {
        case .create: return has(createVerb, in: visible)
        case .list: return has(listVerb, in: visible)
        case .update: return has(updateVerb, in: visible)
        case .complete: return has(completeVerb, in: visible)
        case .cancel: return has(cancelVerb, in: visible)
        case .snooze: return has(snoozeVerb, in: visible)
        }
    }

    public static func hasAnyActionVerb(_ text: String) -> Bool {
        ReminderAction.allCases.contains { hasActionVerb(text, $0) }
    }

    public static func hasExplicitContext(_ text: String) -> Bool {
        !parse(text).isEmpty
    }

    private static func has(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
