import Foundation

public protocol OllamaChatting: Sendable {
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage
}
extension OllamaClient: OllamaChatting {}

public protocol ToolInvoking: Sendable {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue
}
extension ToolRunner: ToolInvoking {}

public enum ToolLoopError: Error, LocalizedError, Sendable {
    case tooManyRounds, tooManyCalls, repeatedCall, invalidModelReply
    public var errorDescription: String? {
        switch self {
        case .tooManyRounds, .tooManyCalls, .repeatedCall: "Модель превысила ограничение вызовов функций. Некоторые действия могли уже выполниться; проверьте журнал перед повтором."
        case .invalidModelReply: "Модель вернула пустой или некорректный ответ."
        }
    }
}

public struct ToolLoopResult: Sendable {
    public let reply: String
    public let turn: [OllamaMessage]
}

public struct ToolLoop: Sendable {
    private let model: any OllamaChatting
    private let runner: any ToolInvoking
    private let schemas: [ToolValue]
    public init(model: any OllamaChatting, runner: any ToolInvoking, registry: ToolRegistry = .builtins) {
        self.model = model; self.runner = runner; self.schemas = registry.ollamaSchemas
    }
    public func run(text: String, history: ConversationHistory, settings: ModelSettings,
                    context: ToolContext, speechStyle: String? = nil, userName: String? = nil) async throws -> ToolLoopResult {
        try ConversationHistory.validateUserText(text)
        var turn = [OllamaMessage(role: "user", content: text)]
        var counts: [String: Int] = [:]
        var callCount = 0
        for _ in 0..<4 {
            try Task.checkCancellation()
            let messages = try history.requestMessages(system: ConversationPrompt.system(speechStyle: speechStyle, userName: userName, obsidian: context.obsidian),
                                                       current: turn, tools: schemas, contextTokens: settings.contextTokens)
            let reply = try await model.chat(messages: messages, tools: schemas, settings: settings)
            try Task.checkCancellation()
            guard reply.role == "assistant" else { throw ToolLoopError.invalidModelReply }
            let calls = reply.toolCalls ?? []
            if calls.isEmpty {
                guard !reply.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolLoopError.invalidModelReply }
                turn.append(reply)
                return ToolLoopResult(reply: reply.content, turn: turn)
            }
            guard callCount + calls.count <= 8 else { throw ToolLoopError.tooManyCalls }
            turn.append(reply)
            for call in calls {
                try Task.checkCancellation()
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                let data = try encoder.encode(ToolValue.object(call.function.arguments))
                let identity = call.function.name + ":" + String(decoding: data, as: UTF8.self)
                counts[identity, default: 0] += 1
                guard counts[identity, default: 0] <= 2 else { throw ToolLoopError.repeatedCall }
                callCount += 1
                let output: String
                do {
                    let value = try await runner.invoke(name: call.function.name, arguments: call.function.arguments,
                                                        source: .llm, context: context)
                    output = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                } catch is CancellationError { throw CancellationError() }
                catch ToolRunnerError.denied { output = "Ошибка: пользователь отменил действие; оно не выполнено." }
                catch { output = "Ошибка выполнения функции: \(error.localizedDescription)" }
                let bounded = output.count > 8000 ? String(output.prefix(7985)) + "… [сокращено]" : output
                turn.append(OllamaMessage(role: "tool", content: bounded, toolName: call.function.name))
            }
        }
        throw ToolLoopError.tooManyRounds
    }
}
