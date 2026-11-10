import Foundation

public struct MemoryChatBridge: Sendable {
    private let runner: ToolRunner
    private let memory: MemoryService
    public init(runner: ToolRunner, memory: MemoryService) { self.runner = runner; self.memory = memory }

    public func respond(text: String, hasAttachments: Bool,
                        task: ToolTaskState? = nil) async throws -> ToolLoopResult? {
        if let task, case let .memoryChoice(records) = task.pending {
            return try await continueChoice(text: text, records: records)
        }
        if !hasAttachments, let compound = try await compoundRememberAndShow(text: text) {
            return compound
        }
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
        let context = ToolContext(memory: memory, memoryIntent: intent, memoryExpectedRevision: revision)
            .authorizingUserRequest(text, selection: .action)
        let result: ToolValue
        do {
            result = try await runner.invoke(name: tool, arguments: [:], source: .llm, context: context)
        } catch ToolRunnerError.timeout {
            throw PartialExecutionError(completed: [], reason: "Время ожидания памяти истекло; проверь сохранённые записи перед повтором.")
        } catch is CancellationError {
            throw PartialExecutionError(completed: [], reason: "Проверь сохранённые записи перед повтором.", cancelled: true)
        } catch {
            guard case let .forget(reference) = intent,
                  (error as? MemoryStoreError) == .notFound || (error as? MemoryServiceError) == .ambiguous else { throw error }
            return try await chooseForget(text: text, reference: reference)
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

    /// "Запомни X и покажи сохранённое" is one user turn with two explicit
    /// memory operations. The second part must not be stored as memory text.
    private func compoundRememberAndShow(text: String) async throws -> ToolLoopResult? {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?i)^\s*запомни\s*[:,]?\s*(.*?)\s*,?\s+(?:и|затем|потом)\s+(?:покажи|показать)\s+(?:сохранённое|сохраненное|память|что\s+ты\s+запомнила).*$"#) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var payload = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["о том, что я ", "о том, что ", "что я ", "что "] where payload.lowercased().hasPrefix(prefix) {
            payload = String(payload.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        guard !payload.isEmpty else { return nil }
        let remember = MemoryIntent.remember(payload)
        let saveContext = ToolContext(memory: memory, memoryIntent: remember)
            .authorizingUserRequest(text, selection: .action)
        _ = try await runner.invoke(name: "memory_save", arguments: [:], source: .userSelection, context: saveContext)
        let listContext = ToolContext(memory: memory, memoryIntent: .show)
        let listed = try await runner.invoke(name: "memory_list", arguments: [:], source: .userSelection, context: listContext)
        let lines: [String]
        if case let .array(records) = listed {
            lines = records.compactMap { value -> String? in
                guard case let .object(fields) = value, case let .string(text)? = fields["text"] else { return nil }
                return "• " + text
            }
        } else { lines = [payload] }
        let reply = lines.isEmpty ? "Запомнила." : "Запомнила.\nСохранено:\n" + lines.joined(separator: "\n")
        return ToolLoopResult.memoryReply(userText: text, reply: reply)
    }

    private func chooseForget(text: String, reference: String) async throws -> ToolLoopResult {
        let records = try await memory.list().records
        let lower = reference.lowercased()
        let candidates = records.filter { record in
            if lower.contains("предпочт") || lower.contains("напит") { return record.kind == .preference }
            if lower.contains("факт") { return record.kind == .fact }
            return true
        }
        if candidates.isEmpty {
            return ToolLoopResult.memoryReply(userText: text, reply: "Сохранённых записей по этой просьбе нет.")
        }
        if candidates.count == 1, let record = candidates.first {
            try await forget(record: record, text: text, source: .llm)
            return ToolLoopResult.memoryReply(userText: text, reply: "Забыла запись. Текст предыдущей переписки остаётся; начни новый чат, чтобы исключить его из контекста.")
        }
        let list = candidates.enumerated().map { "\($0.offset + 1). \($0.element.text)" }.joined(separator: "\n")
        let question = "Найдено несколько записей. Какую забыть?\n\(list)"
        let pending = ToolTaskState(originalText: text, effects: [.memory],
                                    pending: .memoryChoice(records: candidates))
        return ToolLoopResult(reply: question,
                              turn: [OllamaMessage(role: "user", content: text),
                                     OllamaMessage(role: "assistant", content: question)],
                              pending: pending, status: .needsClarification)
    }

    private func continueChoice(text: String, records: [MemoryRecord]) async throws -> ToolLoopResult? {
        if ["отмена", "отмени", "отменить"].contains(text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
            return ToolLoopResult.memoryReply(userText: text, reply: "Выбор отменён.")
        }
        let selected: MemoryRecord?
        switch ChoiceReply.parse(text, count: records.count) {
        case .selected(let index): selected = records[index]
        case .cancel: return ToolLoopResult.memoryReply(userText: text, reply: "Выбор отменён.")
        case .unrelated:
            let lower = text.lowercased()
            let matches = records.filter { lower.contains($0.text.lowercased()) || $0.text.lowercased().contains(lower) }
            selected = matches.count == 1 ? matches[0] : nil
        }
        guard let selected else { return nil }
        try await forget(record: selected, text: text, source: .userSelection)
        return ToolLoopResult.memoryReply(userText: text, reply: "Забыла запись. Текст предыдущей переписки остаётся; начни новый чат, чтобы исключить его из контекста.")
    }

    private func forget(record: MemoryRecord, text: String, source: ToolSource) async throws {
        let context = ToolContext(memory: memory,
                                  memoryIntent: .forgetRecord(id: record.id, revision: record.revision))
            .authorizingUserRequest(text, selection: .action)
        _ = try await runner.invoke(name: "memory_forget", arguments: [:], source: source, context: context)
    }
}
