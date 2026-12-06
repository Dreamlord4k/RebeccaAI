import AppKit
import Foundation
import RebeccAICore
import SwiftUI
import UniformTypeIdentifiers

enum ChatActivity: Equatable {
    case idle, waiting, generating
}

enum ChatThinkingChoice: String, CaseIterable, Identifiable, Hashable {
    case automatic
    case fast
    case think

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "По умолчанию"
        case .fast: "Быстро"
        case .think: "Подумать"
        }
    }

    var mode: ThinkingMode? {
        switch self {
        case .automatic: nil
        case .fast: .never
        case .think: .always
        }
    }
}

struct TaskCardState: Identifiable {
    let id = UUID()
    let date: String
    let tasks: [TaskItem]
    let source: TaskSource
    let message: String
}

struct ChatLine: Identifiable {
    let id: UUID
    let role: String
    let text: String
    let attachments: [ChatAttachment]
    let links: [PresentationResult.Link]
    let outcome: PresentationResult.Outcome?
    let timestamp: Date?
    let toolName: String?

    init(id: UUID = UUID(), role: String, text: String, attachments: [ChatAttachment] = [],
         links: [PresentationResult.Link] = [], outcome: PresentationResult.Outcome? = nil,
         timestamp: Date? = Date(), toolName: String? = nil) {
        self.id = id; self.role = role; self.text = text; self.attachments = attachments
        self.links = links; self.outcome = outcome
        self.timestamp = timestamp; self.toolName = toolName
    }
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var input = ""
    @Published var lines: [ChatLine] = []
    @Published var message = ""
    @Published var announcement: String?
    @Published var taskCard: TaskCardState?
    @Published var streamedText = ""
    @Published var activity: ChatActivity = .idle
    @Published var estimatedContext: Int?
    @Published var estimatedContextLimit: Int?
    @Published var requestModelName: String?
    @Published var lastTelemetry: OllamaTelemetry?
    @Published var currentTelemetry: OllamaTelemetry?
    @Published var speedHistory: [Double] = []
    @Published var busy = false
    @Published var canRetry = false
    @Published var websiteChoice: WebsiteChoiceRequired?
    @Published var websiteAddress = ""
    @Published var rememberWebsite = false
    var saveSiteAlias: ((String, String) async throws -> Void)?
    var onNewChat: (() -> Void)?
    @Published var applicationChoice: ApplicationChoiceRequired?
    @Published var intentChoice = false
    /// Missing path or candidate choice that continues the same task.
    @Published private(set) var pendingTask: ToolTaskState?
    @Published var targetLedger = ConversationTargetLedger()
    @Published var choiceBusy = false
    @Published var attachments: [ChatAttachment] = []
    @Published var attachmentError: String?
    @Published var attachmentBusy = false
    @Published var thinkingDecision: ThinkingDecision?
    /// Per-message UI override. Reset after the request finishes.
    @Published var messageThinkingChoice: ChatThinkingChoice = .automatic
    @Published var conversations: [ConversationIndexEntry] = []
    @Published var conversationError: String?
    @Published var contextNotice: String?
    @Published var contextEstimate: ContextEstimate?
    var currentSummary: ContextSummary?
    private var pendingChoiceCompleted: [String] = []
    private var pendingChoiceContinuation: CheckedContinuation<ToolValue, any Error>?
    private var pendingIntentText: String?
    private var lastRequestText = ""
    private var lastAttachments: [ChatAttachment] = []
    private var attachmentTask: Task<Void, Never>?
    private var attachmentOperationID = UUID()
    private var requestHasTools = false
    private var telemetryModelName: String?
    private var memoryWarning: String?
    private var factLog = AmbientFactChatLog()
    let services: ToolServices
    var history = ConversationHistory()
    private var task: Task<Void, Never>?
    private var choiceTask: Task<Void, Never>?
    var sessionID = UUID()
    let conversationStore: ConversationStore?
    var conversationRevision = 0
    var currentTurnID: UUID?
    var didRestoreArchive = false
    typealias AttachmentLoader = @Sendable (URL) async throws -> ChatAttachment
    typealias AttachmentDataLoader = @Sendable (Data, String) async throws -> ChatAttachment
    private let attachmentLoader: AttachmentLoader
    private let attachmentDataLoader: AttachmentDataLoader

    init(services: ToolServices,
         conversationStore: ConversationStore? = nil,
         attachmentLoader: @escaping AttachmentLoader = { url in
             try await Task.detached(priority: .userInitiated) {
                 try AttachmentProcessor.load(url: url)
             }.value
         },
         attachmentDataLoader: @escaping AttachmentDataLoader = { data, name in
             try await Task.detached(priority: .userInitiated) {
                 try AttachmentProcessor.load(data: data, displayName: name)
             }.value
         }) {
        self.services = services
        self.conversationStore = conversationStore
        self.attachmentLoader = attachmentLoader
        self.attachmentDataLoader = attachmentDataLoader
    }

    /// Actual global mode behind the “По умолчанию” inheritance choice.
    var automaticThinkingHint: String {
        let mode = services.settings?.model.thinkingMode ?? .auto
        return "Как в настройках: \(mode.title)"
    }

    func send(intent: RequestIntent? = nil) {
        guard !busy, !choiceBusy else { return }
        applicationChoice = nil
        websiteChoice = nil
        pendingChoiceCompleted = []
        guard !attachmentBusy else { message = "Дождитесь обработки вложений."; return }
        let activeAttachments = attachments
        do { try AttachmentPolicy.validateTotal(activeAttachments) }
        catch { message = error.localizedDescription; return }
        let originalText = (intent == nil ? input : pendingIntentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let text = originalText.isEmpty && !activeAttachments.isEmpty ? "Опиши вложение." : originalText
        let requestTask: ToolTaskState?
        if let pendingTask {
            requestTask = pendingTask.pending == nil && !Self.isContinuationCommand(text) ? nil : pendingTask
        } else {
            requestTask = nil
        }
        do { try ConversationHistory.validateUserText(text) }
        catch { message = error.localizedDescription; return }
        if !services.busy && !services.status.isEmpty {
            lines.append(ChatLine(role: "Действие", text: services.status))
            services.status = ""
        }
        let modelName = services.settings?.model.name ?? ModelSettings().name
        if let previous = telemetryModelName, previous != modelName {
            lastTelemetry = nil
            speedHistory.removeAll()
        }
        telemetryModelName = modelName
        input = ""
        streamedText = ""
        estimatedContext = nil
        estimatedContextLimit = nil
        requestModelName = nil
        canRetry = false
        lastRequestText = originalText
        lastAttachments = activeAttachments
        requestHasTools = false
        if intent == nil {
            lines.append(ChatLine(role: "Вы", text: originalText, attachments: activeAttachments))
        }
        intentChoice = false
        pendingIntentText = nil
        announcement = nil
        currentTelemetry = nil
        memoryWarning = nil
        conversationError = nil
        contextEstimate = nil
        message = ""
        activity = .waiting
        busy = true
        services.onPoseChange?(.thinking)
        let thinkingOverride = messageThinkingChoice.mode
        let generation = sessionID
        task = Task {
            defer {
                if self.sessionID == generation {
                    self.messageThinkingChoice = .automatic
                    busy = false
                    activity = .idle
                    task = nil
                }
            }
            do {
                thinkingDecision = nil
                let archivedTurn = await archiveBeginTurn(
                    text: text, attachments: activeAttachments, generation: generation
                )
                let targetTurnID = archivedTurn?.id ?? generation
                guard generation == self.sessionID else { return }
                let response: ToolLoopResult
                if let memoryResponse = try await services.memoryChat(text: text, hasAttachments: !activeAttachments.isEmpty,
                                                                       task: requestTask) {
                    guard generation == self.sessionID else { return }
                    pendingTask = memoryResponse.pending
                    response = memoryResponse
                } else {
                    try Task.checkCancellation()
                    guard generation == self.sessionID else { return }
                    response = try await services.chat(text: text, history: history, summary: currentSummary,
                                                       intent: intent,
                                                       task: requestTask,
                                                       attachments: activeAttachments,
                                                       thinkingOverride: thinkingOverride,
                                                       onThinking: { decision in
                        await MainActor.run { if generation == self.sessionID { self.thinkingDecision = decision } }
                    }, onStatus: { status in
                        if generation == self.sessionID { self.message = status }
                    }, onMemoryUnavailable: { warning in
                        await MainActor.run {
                            if generation == self.sessionID { self.memoryWarning = warning }
                        }
                    }, onDelta: { delta in
                        await MainActor.run {
                            guard generation == self.sessionID else { return }
                            self.activity = .generating
                            self.appendDelta(delta)
                        }
                    }, onToolEvent: { event in
                        await MainActor.run { if generation == self.sessionID { self.recordToolEvent(event) } }
                    }, targetLedger: targetLedger, onTargetConfirmed: { name, arguments, result in
                        if let store = self.conversationStore, archivedTurn != nil {
                            do {
                                let saved = try await store.recordTarget(sessionID: generation, turnID: targetTurnID,
                                                                         tool: name, arguments: arguments, result: result)
                                await MainActor.run {
                                    if generation == self.sessionID {
                                        self.targetLedger = saved
                                        if let date = self.taskDate(from: result) {
                                            Task { await self.showTaskCard(date: date, persist: true) }
                                        }
                                    }
                                }
                            } catch {
                                await MainActor.run { if generation == self.sessionID {
                                    self.targetLedger.record(tool: name, arguments: arguments, result: result,
                                                             turnID: targetTurnID)
                                    self.conversationError = "Цель файла не сохранена: \(error.localizedDescription)"
                                    if let date = self.taskDate(from: result) {
                                        Task { await self.showTaskCard(date: date, persist: false) }
                                    }
                                } }
                            }
                        } else {
                            await MainActor.run { if generation == self.sessionID {
                                self.targetLedger.record(tool: name, arguments: arguments, result: result,
                                                         turnID: targetTurnID)
                                if let date = self.taskDate(from: result) {
                                    Task { await self.showTaskCard(date: date, persist: false) }
                                }
                            } }
                        }
                    }, onEstimate: { estimate, limit, name in
                        await MainActor.run { if generation == self.sessionID { self.recordEstimate(estimate, limit: limit, name: name) } }
                    }, onContextPlan: { estimate in
                        await MainActor.run {
                            guard generation == self.sessionID else { return }
                            self.contextEstimate = estimate
                            if let warning = estimate.warning { self.contextNotice = warning }
                        }
                    }, onTelemetry: { telemetry in
                        await MainActor.run { if generation == self.sessionID { self.recordTelemetry(telemetry) } }
                    }, onProgress: {
                        await MainActor.run { if generation == self.sessionID { self.activity = .generating } }
                    }, onChoice: { choice, completed in
                        try await self.waitForChoice(choice, completed: completed, generation: generation)
                    })
                }
                guard generation == self.sessionID else { return }
                pendingTask = response.pending
                if let archivedTurn {
                    await archiveFinishTurn(archivedTurn, messages: response.turn, generation: generation)
                }
                guard generation == self.sessionID else { return }
                streamedText = ""
                activity = .idle
                let answer = ChatLine(role: "Ответ", text: response.reply)
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    lines.append(answer)
                } else {
                    withAnimation(.easeOut(duration: 0.16)) { lines.append(answer) }
                }
                if let status = outcomeLine(for: response) { lines.append(status) }
                if let currentTelemetry {
                    lastTelemetry = currentTelemetry
                    if let speed = currentTelemetry.tokensPerSecond {
                        speedHistory.append(speed)
                        if speedHistory.count > 30 { speedHistory.removeFirst(speedHistory.count - 30) }
                    }
                    self.currentTelemetry = nil
                }
                do {
                    try history.append(response.turn)
                    attachments.removeAll()
                    attachmentError = nil
                    message = composedMessage(services.logError)
                }
                catch {
                    attachments.removeAll()
                    lastAttachments.removeAll()
                    message = composedMessage("Ответ получен, но этот ход не сохранён в истории: \(error.localizedDescription)")
                    await services.recordDiagnostic(error)
                }
                let newTurnTokens = (try? ConversationHistory.estimateRequestTokens(
                    messages: response.turn, tools: []
                )) ?? 0
                await compactIfNeeded(generation: generation, newTurnTokens: newTurnTokens)
                guard generation == sessionID else { return }
                services.onPoseChange?(.speaking)
            } catch is IntentChoiceRequired {
                guard generation == self.sessionID else { return }
                pendingIntentText = text
                intentChoice = true
                activity = .idle
                message = "Поговорить об этом или выполнить действие?"
                services.onPoseChange?(.idle)
            } catch let partialChoice as PartialChoiceError {
                guard generation == self.sessionID else { return }
                activity = .idle
                pendingChoiceCompleted = partialChoice.completed
                let prefix = partialChoice.completed.isEmpty ? "" : "Часть действий уже выполнена. "
                switch partialChoice.choice {
                case .website(let choice):
                    websiteChoice = choice
                    websiteAddress = ""
                    rememberWebsite = false
                    message = prefix + (choice.candidates.isEmpty ? "Укажите адрес сайта «\(choice.name)»." : "Выберите адрес сайта «\(choice.name)» или введите другой.")
                    if choice.historyUnavailable { message += " Некоторые источники истории недоступны." }
                case .application(let choice):
                    applicationChoice = choice
                    message = prefix + "Выберите приложение или отмените."
                }
                services.onPoseChange?(.idle)
            } catch let choice as WebsiteChoiceRequired {
                guard generation == self.sessionID else { return }
                activity = .idle
                websiteChoice = choice
                websiteAddress = ""
                rememberWebsite = false
                message = choice.candidates.isEmpty ? "Укажите адрес сайта «\(choice.name)»." : "Выберите адрес сайта «\(choice.name)» или введите другой."
                if choice.historyUnavailable { message += " Некоторые источники истории недоступны." }
                services.onPoseChange?(.idle)
            } catch let choice as ApplicationChoiceRequired {
                guard generation == self.sessionID else { return }
                activity = .idle
                applicationChoice = choice
                message = "Выберите приложение или отмените."
                services.onPoseChange?(.idle)
            } catch let partial as PartialExecutionError {
                guard generation == self.sessionID else { return }
                activity = .idle
                preservePartialStream()
                canRetry = false
                pendingTask = partial.cancelled ? nil : partial.task
                message = composedMessage(errorMessage(partial))
                services.onPoseChange?(partial.cancelled ? .idle : .error)
            } catch is CancellationError {
                guard generation == self.sessionID else { return }
                activity = .idle
                if generation == self.sessionID { currentTelemetry = nil }
                preservePartialStream()
                canRetry = !requestHasTools
                message = composedMessage("Запрос остановлен. Если были подтверждены действия, проверьте журнал.")
                services.onPoseChange?(.idle)
            } catch {
                guard generation == self.sessionID else { return }
                activity = .idle
                if generation == self.sessionID { currentTelemetry = nil }
                preservePartialStream()
                canRetry = !requestHasTools
                message = composedMessage(errorMessage(error), services.logError)
                services.onPoseChange?(.error)
            }
        }
    }

    func showTaskCard(date rawDate: String? = nil, persist: Bool = true) async {
        let date = rawDate ?? services.tasks.today()
        do {
            let result = try await services.tasks.list(date: date, obsidian: services.settings?.obsidian)
            taskCard = TaskCardState(date: result.date, tasks: result.tasks,
                                     source: result.source, message: result.message)
            if persist, currentTurnID == nil, let store = conversationStore {
                await persistTaskCard(date: result.date, store: store)
            }
        } catch {
            taskCard = nil
            conversationError = "Задачи недоступны: \(error.localizedDescription)"
        }
    }

    func closeTaskCard() async {
        guard let store = conversationStore, currentTurnID == nil else {
            taskCard = nil
            return
        }
        taskCard = nil
        do {
            let session = try await store.setTaskCardDate(
                sessionID: sessionID, date: nil, expectedRevision: conversationRevision
            )
            conversationRevision = session.revision
            await refreshConversationList()
        } catch {
            conversationError = "Карточка задач не закрыта: \(error.localizedDescription)"
        }
    }

    func refreshTaskCard() async {
        guard let card = taskCard else { return }
        await showTaskCard(date: card.date, persist: false)
    }

    func toggleTask(number: Int) async {
        guard let card = taskCard, let task = card.tasks.first(where: { $0.order == number }) else { return }
        do {
            _ = try await services.tasks.setCompleted(
                date: card.date, numbers: [number], completed: !task.isCompleted,
                obsidian: services.settings?.obsidian,
                expectedTargets: [TaskTarget(task: task)]
            )
            await showTaskCard(date: card.date, persist: false)
        } catch {
            conversationError = "Задача не изменена: \(error.localizedDescription)"
        }
    }

    func persistTaskCardDate() async {
        guard let card = taskCard, let store = conversationStore, currentTurnID == nil else { return }
        await persistTaskCard(date: card.date, store: store)
    }

    private func persistTaskCard(date: String, store: ConversationStore) async {
        await ensureTaskCardSession(store: store)
        do {
            let session = try await store.setTaskCardDate(
                sessionID: sessionID, date: date, expectedRevision: conversationRevision
            )
            conversationRevision = session.revision
            await refreshConversationList()
        } catch {
            conversationError = "Карточка задач не сохранена: \(error.localizedDescription)"
        }
    }

    private func taskDate(from value: ToolValue) -> String? {
        guard case let .object(fields) = value, case let .string(date)? = fields["date"] else { return nil }
        return date
    }

    private func ensureTaskCardSession(store: ConversationStore) async {
        do {
            _ = try await store.load(sessionID)
        } catch ConversationStoreError.notFound {
            do {
                let session = try await store.create(id: sessionID, title: "Задачи")
                conversationRevision = session.revision
            } catch {
                conversationError = "Чат для задач не создан: \(error.localizedDescription)"
            }
        } catch {
            conversationError = "Чат для задач недоступен: \(error.localizedDescription)"
        }
    }

    /// Display-only fact line. It is not added to history or the archive and
    /// never triggers a model request; repeated clicks are ignored.
    func showAmbientFact(_ fact: AmbientFact) {
        guard let text = factLog.consume(fact) else { return }
        announcement = nil
        lines.append(ChatLine(role: "Факт", text: text))
    }

    func appendSelectionTranslation(_ result: SelectionTranslation) {
        announcement = nil
        lines.append(ChatLine(role: "Вы", text: result.source))
        lines.append(ChatLine(role: "Ответ", text: result.text))
        NSLog("S7 chat: appended translation sourceChars=%d translationChars=%d",
              result.source.count, result.text.count)
        do {
            try history.append([
                OllamaMessage(role: "user", content: result.source),
                OllamaMessage(role: "assistant", content: result.text),
            ])
        } catch {
            message = "Перевод виден в чате, но не добавлен в контекст модели: \(error.localizedDescription)"
        }
        let generation = sessionID
        Task {
            await archiveImmediateTurn(userText: result.source, assistantText: result.text,
                                       generation: generation)
        }
    }

    private static func isContinuationCommand(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["продолжай", "продолжи", "продолжить", "дальше", "заверши", "завершить"].contains(value)
    }

    func newChat() {
        finishPendingChoice(.failure(CancellationError()))
        task?.cancel()
        choiceTask?.cancel()
        services.cancel()
        pendingTask = nil
        targetLedger = ConversationTargetLedger()
        sessionID = UUID()
        conversationRevision = 0
        currentTurnID = nil
        didRestoreArchive = true
        contextNotice = nil
        conversationError = nil
        currentSummary = nil
        contextEstimate = nil
        task = nil
        choiceTask = nil
        busy = false
        choiceBusy = false
        history.clear()
        lines.removeAll()
        attachments.removeAll()
        lastAttachments.removeAll()
        attachmentError = nil
        attachmentBusy = false
        thinkingDecision = nil
        messageThinkingChoice = .automatic
        attachmentOperationID = UUID()
        attachmentTask?.cancel()
        attachmentTask = nil
        input = ""
        streamedText = ""
        activity = .idle
        announcement = nil
        taskCard = nil
        message = "Новый чат."
        memoryWarning = nil
        estimatedContext = nil
        estimatedContextLimit = nil
        requestModelName = nil
        lastTelemetry = nil
        currentTelemetry = nil
        speedHistory.removeAll()
        canRetry = false
        requestHasTools = false
        websiteChoice = nil
        applicationChoice = nil
        intentChoice = false
        pendingIntentText = nil
        pendingChoiceCompleted = []
        websiteAddress = ""
        rememberWebsite = false
        factLog = AmbientFactChatLog()
        services.status = ""
        onNewChat?()
        services.onPoseChange?(.idle)
    }
    private func appendDelta(_ delta: String) { streamedText += delta }
    func composedMessage(_ parts: String...) -> String {
        ([memoryWarning, conversationError, contextNotice] + parts)
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private func outcomeLine(for response: ToolLoopResult) -> ChatLine? {
        switch response.status {
        case .partial:
            let text = response.completed.isEmpty
                ? "Выполнено частично; проверьте журнал."
                : "Выполнено частично: \(response.completed.count) действий; проверьте журнал."
            return ChatLine(role: "Действие", text: text, outcome: .partial)
        case .failed:
            return ChatLine(role: "Действие", text: "Задача не выполнена; проверьте журнал.", outcome: .failed)
        case .answered, .needsClarification:
            return nil
        }
    }

    private func errorMessage(_ error: Error) -> String {
        if error is ToolRunnerError || error is ToolLoopError
            || error is PartialExecutionError || error is PartialChoiceError {
            let presented = ToolPresentation.failure(name: "", arguments: [:], error: error)
            return [presented.summary, presented.detail]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }
        return error.localizedDescription
    }
    private func recordEstimate(_ estimate: Int, limit: Int, name: String) {
        if let previous = telemetryModelName, previous != name {
            lastTelemetry = nil
            currentTelemetry = nil
            speedHistory.removeAll()
        }
        telemetryModelName = name
        estimatedContext = estimate
        estimatedContextLimit = limit
        requestModelName = name
    }
    private func recordTelemetry(_ telemetry: OllamaTelemetry) {
        currentTelemetry = telemetry
    }
    private func recordToolEvent(_ event: ChatToolEvent) {
        switch event {
        case let .started(id, name):
            requestHasTools = true
            activity = .waiting
            lines.append(ChatLine(id: id, role: "Действие", text: "Выполняю действие…", toolName: name))
        case let .finished(id, presentation):
            activity = .generating
            let previous = lines.first { $0.id == id }
            let line = ChatLine(id: id, role: "Действие", text: presentation.summary,
                                links: presentation.links, outcome: presentation.outcome,
                                timestamp: previous?.timestamp, toolName: previous?.toolName)
            if let index = lines.firstIndex(where: { $0.id == id }) { lines[index] = line }
            else { lines.append(line) }
        }
    }
    private func preservePartialStream() {
        guard !streamedText.isEmpty else { return }
        lines.append(ChatLine(role: "Ответ (не завершён)", text: streamedText))
        streamedText = ""
    }
    func retry() {
        guard canRetry, !busy else { return }
        input = lastRequestText
        attachments = lastAttachments
        send()
    }

    func addAttachments(urls: [URL]) {
        guard !busy, !attachmentBusy, !urls.isEmpty else {
            if attachmentBusy { message = "Дождитесь обработки вложений." }
            return
        }
        attachmentBusy = true
        attachmentError = nil
        let generation = sessionID
        let operationID = UUID()
        attachmentOperationID = operationID
        attachmentTask = Task { [weak self] in
            guard let self else { return }
            var accepted: [ChatAttachment] = []
            var errors: [String] = []
            for url in urls {
                if Task.isCancelled { break }
                do {
                    let item = try await attachmentLoader(url)
                    accepted.append(item)
                } catch {
                    errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
            await MainActor.run {
                guard self.sessionID == generation, self.attachmentOperationID == operationID else { return }
                do {
                    let combined = self.attachments + accepted
                    try AttachmentPolicy.validateTotal(combined)
                    self.attachments = combined
                } catch {
                    errors.append(error.localizedDescription)
                }
                if !errors.isEmpty { self.attachmentError = errors.joined(separator: "\n") }
                self.attachmentBusy = false
                self.attachmentTask = nil
            }
        }
    }

    func addAttachment(data: Data, name: String) {
        guard !busy, !attachmentBusy else { message = "Дождитесь обработки вложений."; return }
        attachmentBusy = true
        attachmentError = nil
        let generation = sessionID
        let operationID = UUID()
        attachmentOperationID = operationID
        attachmentTask = Task { [weak self] in
            guard let self else { return }
            var item: ChatAttachment?
            var failure: String?
            do {
                item = try await attachmentDataLoader(data, name)
            } catch { failure = error.localizedDescription }
            await MainActor.run {
                guard self.sessionID == generation, self.attachmentOperationID == operationID else { return }
                if let item {
                    do {
                        let combined = self.attachments + [item]
                        try AttachmentPolicy.validateTotal(combined)
                        self.attachments = combined
                    } catch { failure = error.localizedDescription }
                }
                self.attachmentError = failure
                self.attachmentBusy = false
                self.attachmentTask = nil
            }
        }
    }

    func removeAttachment(_ id: UUID) {
        attachments.removeAll { $0.id == id }
        if attachments.isEmpty { attachmentError = nil }
    }

    func clearAttachments() {
        attachments.removeAll()
        attachmentError = nil
    }

    func cancelAttachmentProcessing() {
        attachmentOperationID = UUID()
        attachmentTask?.cancel()
        attachmentTask = nil
        attachmentBusy = false
        attachmentError = "Обработка вложения отменена."
    }

    func chooseAttachments() {
        guard !busy, !attachmentBusy else { message = "Дождитесь обработки вложений."; return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .audio, .plainText, .utf8PlainText, .json, .commaSeparatedText, .pdf, .zip]
        panel.title = "Приложить файлы"
        if panel.runModal() == .OK { addAttachments(urls: panel.urls) }
    }
    func cancelIntent() { intentChoice = false; pendingIntentText = nil; message = "Выбор отменён." }
    func chooseWebsite(_ candidate: TargetCandidate) {
        guard let choice = websiteChoice, choice.candidates.contains(candidate) else { return }
        websiteAddress = candidate.address
        submitWebsite(fromHistory: true)
    }
    func submitWebsite(fromHistory: Bool = false) {
        guard let choice = websiteChoice, !choiceBusy else { return }
        let address = websiteAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (try? DesktopLinkAction.validatedURL(address)) != nil else {
            message = "Укажите полный адрес HTTP или HTTPS."
            return
        }
        guard !services.busy else {
            message = "Дождитесь завершения текущего действия."
            return
        }
        choiceBusy = true
        message = "Выполняю выбор…"
        let generation = sessionID
        choiceTask = Task {
            defer { if self.sessionID == generation { choiceBusy = false; choiceTask = nil } }
            if rememberWebsite {
                do {
                    guard let saveSiteAlias else { throw SettingsStoreError.loadRequired }
                    try await saveSiteAlias(choice.name, address)
                } catch {
                    guard generation == self.sessionID else { return }
                    message = "Не удалось сохранить адрес: \(error.localizedDescription)"
                    services.onPoseChange?(.error)
                    return
                }
            }
            do {
                let result = try await services.select(
                    name: "open_url",
                    arguments: ["url": .string(address)],
                    source: fromHistory ? .historySelection : .userSelection,
                    onToolEvent: { event in await MainActor.run { if generation == self.sessionID { self.recordToolEvent(event) } } })
                guard generation == self.sessionID else { return }
                websiteChoice = nil
                pendingChoiceCompleted = []
                let summary = ToolResultText.render(name: "open_url", value: result)
                if pendingChoiceContinuation != nil {
                    message = "Продолжаю запрос…"
                    finishPendingChoice(.success(result))
                    return
                }
                message = "Выбор выполнен. \(summary)"
                appendChoiceHistory(choice: "сайт \(choice.name)", result: summary)
                services.onPoseChange?(.pleased)
            } catch {
                guard generation == self.sessionID else { return }
                message = "Не удалось выполнить выбор: \(error.localizedDescription)"
                services.onPoseChange?(.error)
            }
        }
    }
    func cancelWebsite() {
        guard !choiceBusy else { return }
        finishPendingChoice(.failure(CancellationError()))
        websiteChoice = nil; pendingChoiceCompleted = []; message = "Выбор отменён."
    }
    func chooseApplication(_ candidate: TargetCandidate) {
        guard let choice = applicationChoice, choice.candidates.contains(candidate),
              let bundleID = candidate.bundleIdentifier, !choiceBusy else { return }
        guard !services.busy else {
            message = "Дождитесь завершения текущего действия."
            return
        }
        choiceBusy = true
        message = "Выполняю выбор…"
        let generation = sessionID
        choiceTask = Task {
            defer { if self.sessionID == generation { choiceBusy = false; choiceTask = nil } }
            do {
                let result = try await services.select(
                    name: "open_app_choice",
                    arguments: ["name": .string(choice.name), "path": .string(candidate.address),
                                "bundleId": .string(bundleID), "candidateId": .string(candidate.id)],
                    source: .userSelection,
                    onToolEvent: { event in await MainActor.run { if generation == self.sessionID { self.recordToolEvent(event) } } })
                guard generation == self.sessionID else { return }
                applicationChoice = nil
                pendingChoiceCompleted = []
                let summary = ToolResultText.render(name: "open_app_choice", value: result)
                if pendingChoiceContinuation != nil {
                    message = "Продолжаю запрос…"
                    finishPendingChoice(.success(result))
                    return
                }
                message = "Выбор выполнен. \(summary)"
                appendChoiceHistory(choice: "приложение \(choice.name)", result: summary)
                services.onPoseChange?(.pleased)
            } catch {
                guard generation == self.sessionID else { return }
                message = "Не удалось выполнить выбор: \(error.localizedDescription)"
                services.onPoseChange?(.error)
            }
        }
    }
    func cancelChoice() {
        guard !choiceBusy else { return }
        finishPendingChoice(.failure(CancellationError()))
        applicationChoice = nil; pendingChoiceCompleted = []; message = "Выбор отменён."
    }
    func cancel() { attachmentTask?.cancel(); finishPendingChoice(.failure(CancellationError())); pendingTask = nil; task?.cancel() }

    private func waitForChoice(_ choice: PendingChoice, completed: [String], generation: UUID) async throws -> ToolValue {
        guard generation == sessionID, !Task.isCancelled else { throw CancellationError() }
        return try await withCheckedThrowingContinuation { continuation in
            pendingChoiceContinuation = continuation
            pendingChoiceCompleted = completed
            let prefix = completed.isEmpty ? "" : "Часть действий уже выполнена. "
            switch choice {
            case .website(let website):
                websiteChoice = website
                websiteAddress = ""
                rememberWebsite = false
                message = prefix + "Выберите адрес сайта или введите другой."
            case .application(let application):
                applicationChoice = application
                message = prefix + "Выберите приложение или отмените."
            }
        }
    }

    private func finishPendingChoice(_ result: Result<ToolValue, any Error>) {
        let continuation = pendingChoiceContinuation
        pendingChoiceContinuation = nil
        continuation?.resume(with: result)
    }

    private func appendChoiceHistory(choice: String, result: String) {
        try? history.append([
            OllamaMessage(role: "user", content: "Пользователь выбрал \(choice)."),
            OllamaMessage(role: "assistant", content: "Результат выбора: \(result)"),
        ])
    }
}
