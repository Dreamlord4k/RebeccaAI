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
    case declined, repeatedFailure(String)
    public var errorDescription: String? {
        switch self {
        case .tooManyRounds, .tooManyCalls, .repeatedCall: "Модель превысила ограничение вызовов функций. Некоторые действия могли уже выполниться; проверьте журнал перед повтором."
        case .declined: "Действие отменено пользователем. Некоторые предыдущие действия могли уже выполниться; проверьте журнал."
        case .repeatedFailure(let name): "Функция \(name) повторно завершилась ошибкой. Выполнение остановлено; проверьте журнал: предыдущие действия могли уже выполниться."
        case .invalidModelReply: "Модель вернула пустой или некорректный ответ."
        }
    }
}

private struct ShellExitError: Error, LocalizedError {
    let code: Int
    var errorDescription: String? { "Команда завершилась с кодом \(code). Она могла частично выполниться; проверь журнал." }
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
        var failures: [String: Int] = [:]
        var unresolved: [String: String] = [:]
        var obsidianDispatched = false
        var writtenPaths: [String] = []
        for _ in 0..<8 {
            try Task.checkCancellation()
            let messages = try history.requestMessages(system: ConversationPrompt.system(speechStyle: speechStyle, userName: userName, obsidian: context.obsidian),
                                                       current: turn, tools: schemas, contextTokens: settings.contextTokens)
            let reply = try await model.chat(messages: messages, tools: schemas, settings: settings)
            try Task.checkCancellation()
            guard reply.role == "assistant" else { throw ToolLoopError.invalidModelReply }
            let calls = reply.toolCalls ?? []
            if calls.isEmpty {
                guard !reply.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolLoopError.invalidModelReply }
                if !unresolved.isEmpty {
                    let details = unresolved.keys.sorted().map { "\($0): \(unresolved[$0]!)" }.joined(separator: "; ")
                    let honest = "Не удалось выполнить: \(details). Проверь журнал перед повтором: предыдущие действия могли выполниться."
                    turn.append(OllamaMessage(role: "assistant", content: honest))
                    return ToolLoopResult(reply: honest, turn: turn)
                }
                if obsidianDispatched {
                    let written = writtenPaths.isEmpty ? "" : "Записано: \(writtenPaths.joined(separator: ", ")). "
                    let honest = written + "Запрос на открытие заметки отправлен в Obsidian; отображение окна не проверено."
                    turn.append(OllamaMessage(role: "assistant", content: honest))
                    return ToolLoopResult(reply: honest, turn: turn)
                }
                turn.append(reply)
                return ToolLoopResult(reply: reply.content, turn: turn)
            }
            guard callCount + calls.count <= 16 else { throw ToolLoopError.tooManyCalls }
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
                    if call.function.name == "run_shell", case let .object(fields) = value,
                       case let .integer(code)? = fields["exitCode"], code != 0 { throw ShellExitError(code: code) }
                    if call.function.name == "obsidian_open" { obsidianDispatched = true }
                    if ["write_text", "write_txt"].contains(call.function.name), case let .object(fields) = value,
                       case let .string(path)? = fields["path"] { writtenPaths.append(path) }
                    failures[call.function.name] = 0
                    unresolved.removeValue(forKey: call.function.name)
                    output = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                } catch is CancellationError { throw CancellationError() }
                catch ToolRunnerError.denied { throw ToolLoopError.declined }
                catch {
                    failures[call.function.name, default: 0] += 1
                    unresolved[call.function.name] = error.localizedDescription
                    guard failures[call.function.name, default: 0] < 2 else { throw ToolLoopError.repeatedFailure(call.function.name) }
                    let failure: ToolValue = .object(["error": .boolean(true), "code": .string(String(describing: type(of: error))), "message": .string("Ошибка выполнения: \(error.localizedDescription)"), "next": .string("Проверь параметры и доступные инструменты; не повторяй без причины.")])
                    output = String(decoding: try JSONEncoder().encode(failure), as: UTF8.self)
                }
                let bounded = output.count > 8000 ? String(output.prefix(7985)) + "… [сокращено]" : output
                turn.append(OllamaMessage(role: "tool", content: bounded, toolName: call.function.name))
            }
        }
        throw ToolLoopError.tooManyRounds
    }
}
