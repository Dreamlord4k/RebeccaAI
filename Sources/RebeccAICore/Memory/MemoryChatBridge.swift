import Foundation

public struct MemoryChatBridge: Sendable {
    private let runner: ToolRunner
    private let memory: MemoryService
    public init(runner: ToolRunner, memory: MemoryService) { self.runner = runner; self.memory = memory }

    public func respond(text: String, hasAttachments: Bool) async throws -> ToolLoopResult? {
        guard let intent = MemoryIntent.parse(text) else { return nil }
        if case .clarifyTopic = intent {
            return ToolLoopResult.memoryReply(userText: text, reply: "Укажи тему и запись, например: «Запомни по теме Swift: использую SwiftUI».")
        }
        if case .clarifyPreference = intent {
            return ToolLoopResult.memoryReply(userText: text, reply: "Укажи предпочтение после двоеточия.")
        }
        if hasAttachments {
            return ToolLoopResult.memoryReply(userText: text, reply: "Чтобы сохранить или изменить память, отправь просьбу отдельным сообщением без вложений.")
        }
        let tool: String
        switch intent {
        case .remember, .rememberTopic, .rememberPreference, .address: tool = "memory_save"
        case .forget: tool = "memory_forget"
        case .change: tool = "memory_update"
        case .show: tool = "memory_list"
        case .clear: tool = "memory_clear"
        case .clarifyTopic, .clarifyPreference, .editRecord, .forgetRecord, .setEnabled: throw MemoryToolError.unauthorized
        }
        let revision: Int? = if case .clear = intent { try await memory.list().revision } else { nil }
        let context = ToolContext(memory: memory, memoryIntent: intent, memoryExpectedRevision: revision).authorizingUserRequest(text, selection: .action)
        let result: ToolValue
        do {
            result = try await runner.invoke(name: tool, arguments: [:], source: .llm, context: context)
        } catch ToolRunnerError.timeout {
            throw PartialExecutionError(completed: [], reason: "Время ожидания памяти истекло; проверь сохранённые записи перед повтором.")
        } catch is CancellationError {
            throw PartialExecutionError(completed: [], reason: "Проверь сохранённые записи перед повтором.", cancelled: true)
        }
        let reply: String
        switch intent {
        case .remember, .rememberTopic, .rememberPreference, .address: reply = "Запомнила."
        case .change: reply = "Изменила запись."
        case .forget: reply = "Забыла запись. Текст предыдущей переписки остаётся; начни новый чат, чтобы исключить его из контекста."
        case .clear: reply = "Очистила память. Текст предыдущей переписки остаётся; начни новый чат, чтобы исключить его из контекста."
        case .clarifyTopic, .clarifyPreference, .editRecord, .forgetRecord, .setEnabled: throw MemoryToolError.unauthorized
        case .show:
            guard case let .array(records) = result else { throw MemoryToolError.unavailable }
            let lines = records.compactMap { value -> String? in
                guard case let .object(fields) = value, case let .string(text)? = fields["text"] else { return nil }
                return "• " + text
            }
            reply = lines.isEmpty ? "Память пока пуста." : "Сохранено:\n" + lines.joined(separator: "\n")
        }
        return ToolLoopResult.memoryReply(userText: text, reply: reply)
    }
}
