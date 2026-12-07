import Foundation
import Combine
import RebeccAICore

enum ChatToolEvent: Sendable {
    case started(UUID, String)
    case finished(UUID, PresentationResult)
}

enum ChoiceTestError: Error { case save }

private struct LiveAllow: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { true }
}
private struct LiveAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
actor LivePartialRunner: ToolInvoking {
    let real = ToolRunner(registry: .builtins, approver: LiveAllow(), audit: LiveAudit())
    var names: [String] = []
    private var failWrite = true
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        names.append(name)
        if name == "write_text" && failWrite {
            failWrite = false
            throw ChoiceTestError.save
        }
        return try await real.invoke(name: name, arguments: arguments, source: source, context: context)
    }
}
private actor LivePartialModel: OllamaChatting {
    let directory: String
    let file: String
    let continuation: Bool
    private var step = 0
    init(directory: String, file: String, continuation: Bool) {
        self.directory = directory; self.file = file; self.continuation = continuation
    }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        step += 1
        if !continuation && step == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [
                OllamaToolCall(function: .init(name: "create_directory", arguments: ["path": .string(directory)]))])
        }
        if step == (continuation ? 1 : 2) {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [
                OllamaToolCall(function: .init(name: "write_text", arguments: ["path": .string(file), "text": .string("x")]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}

private actor TargetFlowRunner: ToolInvoking {
    let real: ToolRunner
    let onConfirmed: @Sendable (String, [String: ToolValue], ToolValue) async -> Void
    var names: [String] = []

    init(real: ToolRunner, onConfirmed: @escaping @Sendable (String, [String: ToolValue], ToolValue) async -> Void) {
        self.real = real
        self.onConfirmed = onConfirmed
    }

    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        names.append(name)
        let value = try await real.invoke(name: name, arguments: arguments, source: source, context: context)
        await onConfirmed(name, arguments, value)
        return value
    }
}

private actor TargetFlowModel: OllamaChatting {
    enum Kind { case create, write, read, append }
    let kind: Kind
    let path: String
    let other: String
    private var step = 0

    init(kind: Kind, path: String, other: String) {
        self.kind = kind; self.path = path; self.other = other
    }

    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        step += 1
        switch kind {
        case .create:
            if step == 1 {
                return OllamaMessage(role: "assistant", content: "", toolCalls: [
                    OllamaToolCall(function: .init(name: "write_text",
                                                   arguments: ["path": .string(path), "text": .string("base")]))])
            }
        case .write:
            if step == 1 {
                return OllamaMessage(role: "assistant", content: "", toolCalls: [
                    OllamaToolCall(function: .init(name: "read_text", arguments: ["path": .string(path)]))])
            }
            if step == 2, let version = Self.version(in: messages) {
                return OllamaMessage(role: "assistant", content: "", toolCalls: [
                    OllamaToolCall(function: .init(name: "write_text", arguments: [
                        "path": .string(path), "text": .string("middle"), "version": .string(version),
                    ]))])
            }
        case .read:
            if step == 1 {
                return OllamaMessage(role: "assistant", content: "", toolCalls: [
                    OllamaToolCall(function: .init(name: "read_text", arguments: ["path": .string(other)]))])
            }
        case .append:
            if step == 1 {
                return OllamaMessage(role: "assistant", content: "", toolCalls: [
                    OllamaToolCall(function: .init(name: "read_text", arguments: ["path": .string(path)]))])
            }
            if step == 2, let version = Self.version(in: messages) {
                return OllamaMessage(role: "assistant", content: "", toolCalls: [
                    OllamaToolCall(function: .init(name: "write_text", arguments: [
                        "path": .string(path), "text": .string("tail"),
                        "version": .string(version), "append": .boolean(true),
                    ]))])
            }
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }

    private static func version(in messages: [OllamaMessage]) -> String? {
        for message in messages.reversed() where message.role == "tool" {
            guard let data = message.content.data(using: .utf8),
                  let values = try? JSONDecoder().decode([String: ToolValue].self, from: data),
                  case let .string(value)? = values["version"] else { continue }
            return value
        }
        return nil
    }
}

actor AttachmentGate {
    private var started = false
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?

    func markStarted() { started = true }
    func isStarted() -> Bool { started }
    func waitForRelease() async {
        if released { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

@MainActor final class ToolServices {
    let tasks = TaskService(store: TaskStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("rebeccai-test-tasks-\(UUID().uuidString).json")))

    static let appCandidate = TargetCandidate(id: "test", label: "Test", kind: .application,
                                              source: .applicationCatalog, address: "/tmp/Test.app",
                                              bundleIdentifier: "test.app")
    enum Mode { case partialFailure, toolFailure, cancellable, cancelledPartial, choiceAfterRead, choiceAppAfterRead, interactiveChoice, waiting, lateCompletion, oversizedTurn, success, pendingTask, partialTask, realPartial, targetFlow }
    var mode = Mode.partialFailure
    var settings: Settings?
    var status = ""
    var busy = false
    var logError = ""
    var onPoseChange: ((CharacterPose) -> Void)?
    var invocations = 0
    var selectedCalls = 0
    var delayedChoiceFailure = false
    var selectResult: ToolValue = .object(["status": .string("launched"), "name": .string("Test")])
    var receivedAttachments: [ChatAttachment] = []
    var receivedThinkingOverrides: [ThinkingMode?] = []
    var receivedTask: ToolTaskState?
    var liveRoot: URL?
    var liveRunner: LivePartialRunner?
    var targetPath: String?
    var targetOther: String?
    var simulateMemory = false
    var memoryWarningToSend: String?
    func memoryChat(text: String, hasAttachments: Bool, task: ToolTaskState? = nil) async throws -> ToolLoopResult? {
        guard simulateMemory, MemoryIntent.parse(text) != nil, !hasAttachments else { return nil }
        return ToolLoopResult.memoryReply(userText: text, reply: "Запомнила.")
    }

    func chat(text: String, history: ConversationHistory, summary: ContextSummary? = nil,
              intent: RequestIntent? = nil,
              task: ToolTaskState? = nil,
              attachments: [ChatAttachment] = [],
              thinkingOverride: ThinkingMode? = nil,
              onThinking: @escaping @Sendable (ThinkingDecision) async -> Void = { _ in },
              onStatus: @MainActor (String) -> Void = { _ in },
              onMemoryUnavailable: @escaping @Sendable (String) async -> Void = { _ in },
              onDelta: @escaping @Sendable (String) async -> Void = { _ in },
              onToolEvent: @escaping @Sendable (ChatToolEvent) async -> Void = { _ in },
              targetLedger: ConversationTargetLedger = .init(),
              onTargetConfirmed: @escaping @Sendable (String, [String: ToolValue], ToolValue) async -> Void = { _, _, _ in },
              onEstimate: @escaping @Sendable (Int, Int, String) async -> Void = { _, _, _ in },
              onContextPlan: @escaping @Sendable (ContextEstimate) async -> Void = { _ in },
              onTelemetry: @escaping @Sendable (OllamaTelemetry) async -> Void = { _ in },
              onProgress: @escaping @Sendable () async -> Void = {},
              onChoice: (@Sendable (PendingChoice, [String]) async throws -> ToolValue)? = nil) async throws -> ToolLoopResult {
        invocations += 1
        receivedAttachments = attachments
        receivedThinkingOverrides.append(thinkingOverride)
        receivedTask = task
        if mode == .targetFlow, let path = targetPath, let other = targetOther {
            let kind: TargetFlowModel.Kind = text.contains("Создай") ? .create
                : text.contains("Допиши") ? .append : text.contains("Запиши") ? .write : .read
            let runner = TargetFlowRunner(real: ToolRunner(registry: .builtins, approver: LiveAllow(), audit: LiveAudit()),
                                          onConfirmed: onTargetConfirmed)
            return try await ToolLoop(model: TargetFlowModel(kind: kind, path: path, other: other), runner: runner)
                .run(text: text, history: history, settings: ModelSettings(), context: ToolContext(),
                     targetLedger: targetLedger)
        }
        if mode == .realPartial, let root = liveRoot, let runner = liveRunner {
            let directory = root.appendingPathComponent("folder").path
            let file = URL(fileURLWithPath: directory).appendingPathComponent("note.txt").path
            return try await ToolLoop(model: LivePartialModel(directory: directory, file: file,
                                                              continuation: task != nil), runner: runner)
                .run(text: text, history: history, settings: ModelSettings(), context: ToolContext(), task: task)
        }
        await onEstimate(123, 2048, "test")
        if let warning = memoryWarningToSend {
            await onMemoryUnavailable(warning)
        }
        if mode == .success {
            return ToolLoopResult(reply: "Ответ", turn: [
                OllamaMessage(role: "user", content: text),
                OllamaMessage(role: "assistant", content: "Ответ"),
            ])
        }
        if mode == .partialTask {
            if let task {
                return ToolLoopResult(reply: "Остаток выполнен", turn: [
                    OllamaMessage(role: "user", content: text),
                    OllamaMessage(role: "assistant", content: "Остаток выполнен"),
                ], completed: task.completed + ["write_text — /tmp/work/note.txt"])
            }
            let pending = ToolTaskState(originalText: "Создай папку /tmp/work и файл /tmp/work/note.txt",
                                        effects: [.fileWrite, .directoryWrite],
                                        filePaths: ["/tmp/work/note.txt"],
                                        directoryPaths: ["/tmp/work"],
                                        completed: ["create_directory — /tmp/work"],
                                        remaining: ["write_text — /tmp/work/note.txt"],
                                        operations: [TaskOperation(signature: "write_text:/tmp/work/note.txt",
                                                                   tool: "write_text", target: "/tmp/work/note.txt",
                                                                   state: .failed)])
            throw PartialExecutionError(completed: ["create_directory — /tmp/work"],
                                        remaining: ["write_text — /tmp/work/note.txt"],
                                        task: pending, reason: "Файл записать не удалось.")
        }
        if mode == .pendingTask {
            let pending = ToolTaskState(originalText: text, effects: [.fileWrite], pending: .path(.file))
            return ToolLoopResult(reply: "Укажи полный путь для файла.", turn: [
                OllamaMessage(role: "user", content: text),
                OllamaMessage(role: "assistant", content: "Укажи полный путь для файла."),
            ], pending: pending)
        }
        if mode == .oversizedTurn {
            return ToolLoopResult(reply: "Ответ", turn: [
                OllamaMessage(role: "user", content: text),
                OllamaMessage(role: "assistant", content: String(repeating: "x", count: 17000)),
            ])
        }
        if mode == .lateCompletion {
            try? await Task.sleep(for: .milliseconds(300))
            await onDelta("Старый ответ")
            throw OllamaError.timeout
        }
        if mode == .waiting {
            try await Task.sleep(for: .milliseconds(200))
            throw OllamaError.timeout
        }
        if mode == .toolFailure {
            let id = UUID()
            await onToolEvent(.started(id, "write_text"))
            await onToolEvent(.finished(id, PresentationResult(summary: "Ошибка после записи", outcome: .failed)))
        } else {
            await onDelta("Частичный ответ")
        }
        if mode == .cancellable { try await Task.sleep(for: .seconds(30)) }
        if mode == .cancelledPartial {
            throw PartialExecutionError(completed: ["read_text — /tmp/x"], reason: "Запрос остановлен пользователем.", cancelled: true)
        }
        if mode == .choiceAfterRead {
            throw PartialChoiceError(completed: ["read_text — /tmp/x"],
                                     choice: .website(WebsiteChoiceRequired(name: "unknown")))
        }
        if mode == .choiceAppAfterRead {
            throw PartialChoiceError(completed: ["read_text — /tmp/x"],
                                     choice: .application(ApplicationChoiceRequired(name: "Test", candidates: [Self.appCandidate])))
        }
        if mode == .interactiveChoice {
            guard let onChoice else { throw ConversationError.invalidTurn }
            _ = try await onChoice(.application(ApplicationChoiceRequired(name: "Test", candidates: [Self.appCandidate])), ["read_text — /tmp/x"])
        }
        throw OllamaError.timeout
    }

    func summarizeConversation(oldSummary: ConversationSummaryRecord?,
                               turns: [ConversationTurnRecord],
                               alreadyCoveredTurnIDs: [UUID],
                               budget: ContextBudget,
                               settings: ModelSettings,
                               deadline: Date,
                               maxSummaryTokens: Int? = nil) async throws -> ConversationSummaryRecord {
        ConversationSummaryRecord(text: "Тестовая сводка", coveredTurnIDs: alreadyCoveredTurnIDs + turns.map(\.id),
                                  estimatedTokens: 5)
    }
    func recordDiagnostic(_ error: any Error) async {}
    func cancel() {}
    func startSelectedWebsite(address: String, fromHistory: Bool) {}
    func startSelectedApplication(arguments: [String: ToolValue]) {}
    func select(name: String, arguments: [String: ToolValue], source: ToolSource,
                onToolEvent: @escaping @Sendable (ChatToolEvent) async -> Void) async throws -> ToolValue {
        guard !busy else { throw ToolRunnerError.busy }
        selectedCalls += 1
        if delayedChoiceFailure {
            await withCheckedContinuation { continuation in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { continuation.resume() }
            }
            throw ChoiceTestError.save
        }
        let id = UUID()
        await onToolEvent(.started(id, name))
        await onToolEvent(.finished(id, PresentationResult(summary: "Тестовый результат")))
        return selectResult
    }
}

@main struct Checks {
    @MainActor static func waitUntil(_ predicate: () -> Bool) async throws {
        for _ in 0..<200 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        fatalError("view model did not reach expected state")
    }

    @MainActor static func main() async throws {
        let services = ToolServices()
        let chat = ChatViewModel(services: services)
        services.status = "Сайт открыт"
        chat.input = "Привет"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.lines.first?.text == "Сайт открыт" && services.status.isEmpty)
        precondition(chat.lines.contains { $0.role == "Ответ (не завершён)" && $0.text == "Частичный ответ" })
        precondition(chat.canRetry && chat.estimatedContext == 123 && chat.estimatedContextLimit == 2048)

        services.mode = .toolFailure
        chat.input = "Запиши"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(!chat.canRetry && chat.lines.contains { $0.role == "Действие" && $0.text == "Ошибка после записи" && $0.outcome == .failed })
        precondition(chat.lines.contains { $0.role == "Действие" && $0.displayRole == "ДЕЙСТВИЕ" && $0.timestamp != nil },
                     "tool row must use a public label and retain its start time")
        precondition(services.invocations == 2, "write was retried")

        services.mode = .cancellable
        chat.input = "Расскажи"
        chat.send()
        try await waitUntil { !chat.streamedText.isEmpty }
        precondition(chat.activity == .generating)
        chat.cancel()
        try await waitUntil { !chat.busy }
        precondition(chat.streamedText.isEmpty && chat.lines.filter { $0.role == "Ответ (не завершён)" }.count == 2)
        precondition(chat.activity == .idle)
        precondition(chat.canRetry && services.invocations == 3)

        services.mode = .waiting
        chat.input = "Подожди"
        chat.send()
        precondition(chat.activity == .waiting)
        try await waitUntil { !chat.busy }
        precondition(chat.activity == .idle)

        services.mode = .cancelledPartial
        chat.input = "Прочитай"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(!chat.canRetry && chat.message.contains("Запрос отменён") && !chat.message.contains("read_text"))

        services.mode = .choiceAfterRead
        chat.input = "Открой неизвестный сайт"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.websiteChoice?.name == "unknown" && chat.message.contains("Часть действий уже выполнена") && !chat.message.contains("read_text"))
        chat.websiteAddress = "https://example.com"
        chat.rememberWebsite = true
        chat.saveSiteAlias = { _, _ in throw ChoiceTestError.save }
        chat.submitWebsite()
        try await waitUntil { !chat.choiceBusy }
        precondition(chat.websiteChoice != nil && services.selectedCalls == 0 && chat.message.contains("Не удалось сохранить адрес"))
        services.busy = true
        chat.saveSiteAlias = { _, _ in }
        chat.submitWebsite()
        precondition(chat.websiteChoice != nil && services.selectedCalls == 0 && chat.message.contains("Дождитесь"))
        services.busy = false
        chat.rememberWebsite = false
        chat.submitWebsite()
        chat.submitWebsite()
        try await waitUntil { !chat.choiceBusy }
        precondition(chat.websiteChoice == nil && services.selectedCalls == 1)
        precondition(chat.lines.contains { $0.role == "Действие" && !$0.text.contains("open_url") })

        services.mode = .choiceAppAfterRead
        chat.input = "Открой неизвестное приложение"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.applicationChoice?.name == "Test" && chat.message.contains("Часть действий уже выполнена") && !chat.message.contains("read_text"))
        chat.chooseApplication(ToolServices.appCandidate)
        try await waitUntil { !chat.choiceBusy }
        precondition(chat.applicationChoice == nil && services.selectedCalls == 2)
        precondition(chat.lines.contains { $0.role == "Действие" && !$0.text.contains("open_app_choice") })
        chat.input = "Открой неизвестное приложение"
        chat.send()
        try await waitUntil { !chat.busy }
        services.delayedChoiceFailure = true
        chat.chooseApplication(ToolServices.appCandidate)
        try await waitUntil { services.selectedCalls == 3 }
        chat.newChat()
        try await Task.sleep(for: .milliseconds(80))
        precondition(chat.message == "Новый чат.", "late choice error reached new chat")
        services.delayedChoiceFailure = false
        services.mode = .interactiveChoice
        chat.input = "Прочитай и открой приложение"
        chat.send()
        try await waitUntil { chat.applicationChoice != nil }
        precondition(chat.busy && chat.message.contains("Часть действий уже выполнена") && !chat.message.contains("read_text"))
        chat.chooseApplication(ToolServices.appCandidate)
        try await waitUntil { !chat.busy }
        precondition(chat.applicationChoice == nil && services.selectedCalls == 4)
        chat.announcement = "старая фраза"
        services.mode = .cancellable
        chat.input = "Долгий запрос"
        chat.send()
        try await waitUntil { !chat.streamedText.isEmpty }
        chat.newChat()
        precondition(chat.lines.isEmpty && chat.input.isEmpty && chat.streamedText.isEmpty && chat.announcement == nil)
        precondition(!chat.busy && chat.activity == .idle && chat.websiteChoice == nil && chat.applicationChoice == nil && !chat.intentChoice)
        let attachment = ChatAttachment(kind: .text, displayName: "note.txt", mimeType: "text/plain",
                                        byteCount: 5, text: "привет")
        services.mode = .partialFailure
        chat.attachments = [attachment]
        chat.input = "Смотри вложение"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(services.receivedAttachments.map(\.id) == [attachment.id])
        precondition(chat.lines.last?.attachments.map(\.id) == [attachment.id] || chat.lines.contains { $0.attachments.map(\.id) == [attachment.id] })
        precondition(chat.canRetry)
        chat.retry()
        try await waitUntil { !chat.busy }
        precondition(services.receivedAttachments.map(\.id) == [attachment.id])
        chat.newChat()
        precondition(chat.attachments.isEmpty && chat.attachmentError == nil)
        let beforeMemory = services.invocations
        services.simulateMemory = true
        chat.input = "Запомни чай"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(services.invocations == beforeMemory && chat.lines.contains { $0.role == "Ответ" && $0.text == "Запомнила." })
        services.simulateMemory = false
        services.mode = .partialFailure
        chat.newChat()
        for (choice, expected) in [(ChatThinkingChoice.think, ThinkingMode.always),
                                   (ChatThinkingChoice.fast, ThinkingMode.never)] {
            chat.input = "Проверка режима"
            chat.messageThinkingChoice = choice
            chat.send()
            try await waitUntil { !chat.busy }
            precondition((services.receivedThinkingOverrides.last ?? nil) == expected,
                         "per-message thinking override was not passed")
            precondition(chat.messageThinkingChoice == .automatic,
                         "per-message thinking override did not reset")
        }
        var settings = Settings()
        settings.model.thinkingMode = .always
        services.settings = settings
        precondition(chat.automaticThinkingHint == "Как в настройках: Подумать")
        settings.model.thinkingMode = .never
        services.settings = settings
        precondition(chat.automaticThinkingHint == "Как в настройках: Быстро")
        services.settings = nil
        precondition(chat.automaticThinkingHint == "Как в настройках: Авто")
        services.mode = .success
        services.memoryWarningToSend = "Память недоступна: файл повреждён, данные не изменены."
        chat.newChat()
        chat.input = "Привет"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.message.contains("Память недоступна"),
                     "memory availability warning was not shown in chat status")
        precondition(chat.lines.contains { $0.role == "Ответ" && $0.text == "Ответ" })
        services.memoryWarningToSend = nil
        print("PASS: memory availability warning is visible in chat status")
        chat.input = "черновик"
        let beforeSelectionLines = chat.lines.count
        chat.appendSelectionTranslation(SelectionTranslation(
            source: "Source text 42", text: "Перевод 42", target: .russian,
            appName: "Test", bundleID: "test"))
        precondition(chat.input == "черновик", "selection translation must preserve the draft")
        precondition(chat.lines.count == beforeSelectionLines + 2)
        precondition(chat.lines.suffix(2).map(\.text) == ["Source text 42", "Перевод 42"])
        var clearedSelection = false
        chat.onNewChat = { clearedSelection = true }
        chat.newChat()
        precondition(clearedSelection, "new chat must clear the pending selection result")
        services.mode = .lateCompletion
        chat.newChat()
        chat.input = "Старый запрос"
        chat.send()
        try await Task.sleep(for: .milliseconds(50))
        chat.newChat()
        services.mode = .cancellable
        chat.input = "Новый запрос"
        chat.messageThinkingChoice = .think
        chat.send()
        try await Task.sleep(for: .milliseconds(450))
        precondition(chat.messageThinkingChoice == .think,
                     "old request defer cleared the new message override")
        precondition((services.receivedThinkingOverrides.last ?? nil) == .always,
                     "new request did not receive its own override")
        chat.cancel()
        try await waitUntil { !chat.busy }
        precondition(chat.messageThinkingChoice == .automatic,
                     "new request override did not reset after its own turn")
        services.mode = .oversizedTurn
        chat.newChat()
        let failedAttachment = ChatAttachment(kind: .text, displayName: "too-big.txt", mimeType: "text/plain",
                                              byteCount: 5, text: "привет")
        chat.attachments = [failedAttachment]
        chat.input = "Смотри вложение"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.attachments.isEmpty, "stored large turn kept attachments for resend")
        precondition(!chat.message.contains("не сохранён"))
        precondition(chat.history.turns.count == 1, "large turn must stay in the archive-backed history")
        services.mode = .partialFailure
        chat.input = "Ещё"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(services.receivedAttachments.isEmpty,
                     "stored turn leaked attachments into the next request")
        print("PASS: large turn is stored and attachments are cleared")
        let gate = AttachmentGate()
        let oldURL = URL(fileURLWithPath: "/tmp/v1r-old.txt")
        let newURL = URL(fileURLWithPath: "/tmp/v1r-new.txt")
        let isolated = ChatViewModel(services: services, attachmentLoader: { url in
            if url == oldURL {
                await gate.markStarted()
                await gate.waitForRelease()
                return ChatAttachment(kind: .text, displayName: "old.txt", mimeType: "text/plain",
                                      byteCount: 1, text: "old")
            }
            return ChatAttachment(kind: .text, displayName: "new.txt", mimeType: "text/plain",
                                  byteCount: 1, text: "new")
        }, attachmentDataLoader: { data, name in
            ChatAttachment(kind: .text, displayName: name, mimeType: "text/plain",
                           byteCount: data.count, text: String(decoding: data, as: UTF8.self))
        })
        isolated.addAttachments(urls: [oldURL])
        for _ in 0..<100 {
            if await gate.isStarted() { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let oldStarted = await gate.isStarted()
        isolated.cancelAttachmentProcessing()
        isolated.addAttachments(urls: [newURL])
        try await waitUntil { !isolated.attachmentBusy && isolated.attachments.count == 1 }
        await gate.release()
        try await Task.sleep(for: .milliseconds(100))
        precondition(oldStarted, "old attachment task did not start")
        precondition(isolated.attachments.map(\.displayName) == ["new.txt"],
                     "canceled attachment task mutated newer attachments")
        precondition(isolated.attachmentError == nil,
                     "canceled attachment task changed newer error state")
        precondition(!isolated.attachmentBusy, "canceled attachment task changed newer busy state")
        services.mode = .partialTask
        chat.newChat()
        chat.input = "Создай папку /tmp/work и файл /tmp/work/note.txt"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.pendingTask != nil, "partial task was not kept for continuation")
        services.mode = .success
        chat.input = "Привет"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(services.receivedTask == nil, "unrelated reply resumed a partial task")
        services.mode = .partialTask
        chat.input = "Создай папку /tmp/work и файл /tmp/work/note.txt"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.pendingTask != nil)
        services.mode = .partialTask
        chat.input = "Продолжай"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(services.receivedTask?.remaining == ["write_text — /tmp/work/note.txt"],
                     "continuation did not receive the exact remaining work")
        precondition(chat.pendingTask == nil, "completed continuation kept pending state")
        let liveRoot = FileManager.default.temporaryDirectory.appendingPathComponent("r1-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: liveRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: liveRoot) }
        services.liveRoot = liveRoot
        services.liveRunner = LivePartialRunner()
        services.mode = .realPartial
        chat.newChat()
        chat.input = "Создай папку \(liveRoot.path)/folder и файл \(liveRoot.path)/folder/note.txt с «x»"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.pendingTask != nil && chat.pendingTask?.completed.count == 1,
                     "real ToolLoop partial was not retained")
        chat.input = "Продолжай"
        chat.send()
        try await waitUntil { !chat.busy }
        let liveCalls = await services.liveRunner!.names
        precondition(liveCalls == ["create_directory", "write_text", "write_text"]
                     && (try? String(contentsOfFile: liveRoot.appendingPathComponent("folder/note.txt").path,
                                     encoding: .utf8)) == "x" && chat.pendingTask == nil,
                     "continuation repeated a confirmed effect or lost the remaining write")
        print("PASS: real ToolLoop partial continues through ChatViewModel without replay")
        let targetRoot = FileManager.default.temporaryDirectory.appendingPathComponent("r1-target-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: targetRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: targetRoot) }
        let targetPath = targetRoot.appendingPathComponent("note.txt").path
        let targetOther = targetRoot.appendingPathComponent("other.txt").path
        try "other".write(toFile: targetOther, atomically: true, encoding: .utf8)
        services.targetPath = targetPath
        services.targetOther = targetOther
        services.mode = .targetFlow
        chat.newChat()
        chat.input = "Создай файл \(targetPath) с «base»"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition((try? String(contentsOfFile: targetPath, encoding: .utf8)) == "base",
                     "target file was not created")
        precondition(chat.targetLedger.resolve("Допиши в тот файл") == .path(targetPath),
                     "created target was not retained in the ledger")
        chat.input = "Запиши в тот файл «middle»"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition((try? String(contentsOfFile: targetPath, encoding: .utf8)) == "middle",
                     "target write did not use the confirmed file")
        chat.input = "Прочитай \(targetOther)"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.targetLedger.resolve("Допиши в тот файл") == .path(targetPath),
                     "unrelated read replaced the created target")
        chat.input = "Допиши «tail» в тот файл"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition((try? String(contentsOfFile: targetPath, encoding: .utf8)) == "middletail",
                     "target append did not use the confirmed file")
        precondition(!chat.message.contains("Какой файл"), "target append asked instead of using the ledger")
        print("PASS: confirmed file target survives later turns and drives append without clarification")
        services.mode = .partialTask
        chat.newChat()
        chat.input = "Создай папку /tmp/work и файл /tmp/work/note.txt"
        chat.send()
        try await waitUntil { !chat.busy }
        chat.cancel()
        precondition(chat.pendingTask == nil, "cancel must clear a partial task")
        services.mode = .pendingTask
        chat.newChat()
        chat.input = "Создай файл"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.pendingTask != nil, "path clarification was not kept for the next turn")
        chat.cancel()
        precondition(chat.pendingTask == nil, "cancel must clear the pending task")
        chat.input = "Создай файл"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(chat.pendingTask != nil)
        chat.newChat()
        precondition(chat.pendingTask == nil, "new chat must clear the pending task")
        print("PASS: pending task survives the turn and is cleared by cancel/new chat")
        print("PASS: canceled attachment task cannot mutate a newer operation")
        print("PASS: selection translation preserves the draft and clears on new chat")
        print("PASS: memory request is routed without a model")
        print("PASS: selected-result history, partial stream, cancellation, attachments and safe retry")
        print("PASS: per-message thinking override is passed once and reset")
        print("PASS: late old request cannot clear a new override")
        let factServices = ToolServices()
        let factChat = ChatViewModel(services: factServices)
        let fact = AmbientFact(id: "chat-fact", text: "Короткий проверенный факт.",
                               source: "Fixture source", sourceURL: "https://example.com/fact",
                               checked: "2026-11-13", topic: "test")
        factChat.showAmbientFact(fact)
        factChat.showAmbientFact(fact)
        precondition(factChat.lines.count == 1 && factChat.lines[0].role == "Факт")
        precondition(factChat.lines[0].text.contains(fact.text) && factChat.lines[0].text.contains(fact.source))
        precondition(factChat.history.turns.isEmpty && factServices.invocations == 0)
        print("PASS: fact click appends one sourced line without model history or request")
    }
}
