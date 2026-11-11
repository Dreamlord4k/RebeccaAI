import Foundation

public enum ConversationError: Error, LocalizedError, Sendable {
    case invalidTurn, inputTooLong, historyLimit, requestBudget
    public var errorDescription: String? {
        switch self {
        case .invalidTurn: "Не удалось сохранить диалог."
        case .inputTooLong: "Сообщение должно содержать от 1 до 4000 символов."
        case .historyLimit: "Ответ получен, но этот ход слишком велик для сохранения в истории."
        case .requestBudget: "Запрос не помещается в контекст модели. Сократите запрос или увеличьте контекст."
        }
    }
}

public struct ConversationHistory: Sendable {
    public private(set) var turns: [[OllamaMessage]] = []
    public init() {}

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
        guard size <= 16000 else { throw ConversationError.historyLimit }
        turns.append(messages)
        while turns.count > 12 || turns.reduce(0, { $0 + Self.characters($1) }) > 16000 { turns.removeFirst() }
    }

    public mutating func clear() { turns.removeAll() }

    /// Load trusted archive turns without applying the request-window policy.
    /// The archive is allowed to contain more than the prompt budget.
    public mutating func replace(turns: [[OllamaMessage]]) { self.turns = turns }

    public func requestMessages(system: String, current: [OllamaMessage], tools: [ToolValue], contextTokens: Int,
                                conversationOnly: Bool = false, numPredict: Int = 512) throws -> [OllamaMessage] {
        guard current.first?.role == "user" else { throw ConversationError.invalidTurn }
        if current[0].hasAttachments == false { try Self.validateUserText(current[0].content) }
        let reserve = max(0, min(numPredict, contextTokens))
        let limit = contextTokens - reserve
        guard limit > 0 else { throw ConversationError.requestBudget }
        let systemMessage = OllamaMessage(role: "system", content: system)
        var older = conversationOnly ? turns.compactMap(Self.conversationOnlyTurn) : turns
        var active = current.map(Self.boundedToolMessage)
        func combined() -> [OllamaMessage] { [systemMessage] + older.flatMap { $0 } + active }
        func cost() throws -> Int {
            try Self.estimateRequestTokens(messages: combined(), tools: tools)
        }
        while !older.isEmpty {
            if try cost() <= limit { break }
            older.removeFirst()
        }
        if try cost() > limit {
            for index in active.indices where active[index].role == "tool" {
                let message = active[index]
                let original = message.content
                var low = 0, high = original.count
                while low < high {
                    let mid = (low + high + 1) / 2
                    active[index] = Self.replacingContent(message, String(original.prefix(mid)) + AgentLimits.truncatedSuffix)
                    if try cost() <= limit { low = mid } else { high = mid - 1 }
                }
                active[index] = Self.replacingContent(message, String(original.prefix(low)) + AgentLimits.truncatedSuffix)
                if try cost() <= limit { break }
            }
        }
        guard try cost() <= limit else { throw ConversationError.requestBudget }
        return combined()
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
    private static func boundedToolMessage(_ message: OllamaMessage) -> OllamaMessage {
        guard message.role == "tool", message.content.count > AgentLimits.maxToolOutputCharacters else { return message }
        return replacingContent(message, AgentLimits.boundToolOutput(message.content))
    }

    /// Conversational requests must not receive tool output or tool-call
    /// arguments. A completed action turn still contributes its final answer,
    /// because the next chat request may refer to that result.
    private static func conversationOnlyTurn(_ turn: [OllamaMessage]) -> [OllamaMessage]? {
        guard let input = turn.first, input.role == "user" else { return nil }
        let technical = turn.contains { $0.role == "tool" || $0.toolCalls?.isEmpty == false }
        let action = RequestIntent.classify(input.content) == .action
        guard technical || action else { return turn }
        guard let final = turn.last, final.role == "assistant",
              final.toolCalls?.isEmpty != false,
              !final.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return [input.withoutThinking(), final.withoutThinking()]
    }
    private static func replacingContent(_ message: OllamaMessage, _ content: String) -> OllamaMessage {
        OllamaMessage(role: message.role, content: content, toolCalls: message.toolCalls, toolName: message.toolName,
                      toolCallID: message.toolCallID, images: message.images, hasAttachments: message.hasAttachments,
                      attachmentTokenCost: message.attachmentTokenCost)
    }
}
