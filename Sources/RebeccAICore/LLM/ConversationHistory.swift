import Foundation

public enum ConversationError: Error, LocalizedError, Sendable {
    case invalidTurn, inputTooLong, historyLimit, requestBudget, reserveConflict, recentReserve
    public var errorDescription: String? {
        switch self {
        case .invalidTurn: "Не удалось сохранить диалог."
        case .inputTooLong: "Сообщение должно содержать от 1 до 4000 символов."
        case .historyLimit: "Этот ход слишком велик для локального архива."
        case .requestBudget: "Запрос не помещается в контекст модели. Сократите запрос или увеличьте контекст."
        case .reserveConflict: "Резерв ответа и обязательный контекст не помещаются в выбранный contextLimit. Увеличьте контекст или уменьшите резерв."
        case .recentReserve: "Недостаточно места для последних сообщений: фиксированная часть, резерв summary и последние ходы не помещаются в contextLimit. Увеличьте контекст или сократите запрос."
        }
    }
}

public struct ConversationHistory: Sendable {
    public private(set) var turns: [[OllamaMessage]] = []
    public init() {}

    /// Explicit storage limit; it is not a model-window rule.
    public static let maxStoredTurnCharacters = 500_000

    public static func validateUserText(_ text: String) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 4000 else {
            throw ConversationError.inputTooLong
        }
    }

    public mutating func append(_ messages: [OllamaMessage]) throws {
        guard messages.first?.role == "user", messages.last?.role == "assistant",
              messages.last?.toolCalls?.isEmpty != false else { throw ConversationError.invalidTurn }
        if messages[0].hasAttachments == false { try Self.validateUserText(messages[0].content) }
        let size = Self.characters(messages)
        guard size <= Self.maxStoredTurnCharacters else { throw ConversationError.historyLimit }
        turns.append(messages)
    }

    public mutating func clear() { turns.removeAll() }

    /// Load trusted archive turns without applying the request-window policy.
    /// The archive is allowed to contain more than the prompt budget.
    public mutating func replace(turns: [[OllamaMessage]]) { self.turns = turns }

    public func requestMessages(system: String, current: [OllamaMessage], tools: [ToolValue], contextTokens: Int,
                                conversationOnly: Bool = false, numPredict: Int = 512,
                                summary: ContextSummary? = nil) throws -> [OllamaMessage] {
        try requestPlan(system: system, current: current, tools: tools, contextTokens: contextTokens,
                        conversationOnly: conversationOnly, numPredict: numPredict, summary: summary).messages
    }

    /// One builder for the whole prompt. The archive (`turns`) is read-only here;
    /// only whole turns are selected and tool output may be bounded.
    public func requestPlan(system: String, current: [OllamaMessage], tools: [ToolValue], contextTokens: Int,
                            conversationOnly: Bool = false, numPredict: Int = 512,
                            summary: ContextSummary? = nil) throws -> ContextPlan {
        guard current.first?.role == "user" else { throw ConversationError.invalidTurn }
        if current[0].hasAttachments == false { try Self.validateUserText(current[0].content) }
        return try ContextBuilder.build(
            system: system, current: current, tools: tools, turns: turns, summary: summary,
            contextTokens: contextTokens, outputReserve: numPredict, conversationOnly: conversationOnly
        )
    }

    public static func estimateRequestTokens(messages: [OllamaMessage], tools: [ToolValue]) throws -> Int {
        let stripped = messages.map { message in
            OllamaMessage(role: message.role, content: message.content, toolCalls: message.toolCalls,
                          toolName: message.toolName, toolCallID: message.toolCallID,
                          telemetry: message.telemetry, truncated: message.truncated)
        }
        let data = try JSONEncoder().encode(stripped)
        let toolData = try JSONEncoder().encode(tools)
        let attachments = messages.reduce(0) { $0 + $1.attachmentTokenCost }
        return estimatedTokens(data) + estimatedTokens(toolData) + messages.count * 16 + attachments
    }

    /// Shared approximation for callers that need a text-only estimate before
    /// building a request. Cyrillic is denser in tokens than ASCII prose.
    public static func estimateTextTokens(_ text: String) -> Int {
        estimatedTokens(Data(text.utf8))
    }

    // Approximation only: Cyrillic bytes are generally denser in tokens than ASCII prose.
    private static func estimatedTokens(_ data: Data) -> Int {
        let nonASCII = data.reduce(0) { $0 + ($1 >= 128 ? 1 : 0) }
        return (nonASCII + 1) / 2 + (data.count - nonASCII + 2) / 3
    }
    private static func characters(_ messages: [OllamaMessage]) -> Int {
        let limits = AttachmentLimits()
        return messages.reduce(0) { sum, message in
            let calls = message.toolCalls.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self).count } ?? 0
            let attachmentCost = message.attachmentTokenCost > 0
                ? message.attachmentTokenCost
                : (message.images?.count ?? 0) * limits.imageTokenCost
            return sum + message.content.count + calls + attachmentCost
        }
    }
    /// Conversational requests must not receive tool output or tool-call
    /// arguments. A completed action turn still contributes its final answer,
    /// because the next chat request may refer to that result.
    public static func conversationOnlyMessages(_ turn: [OllamaMessage]) -> [OllamaMessage]? {
        guard let input = turn.first, input.role == "user" else { return nil }
        let technical = turn.contains { $0.role == "tool" || $0.toolCalls?.isEmpty == false }
        let action = RequestIntent.classify(input.content) == .action
        guard technical || action else { return turn }
        guard let final = turn.last, final.role == "assistant",
              final.toolCalls?.isEmpty != false,
              !final.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return [input.withoutThinking(), final.withoutThinking()]
    }
}
