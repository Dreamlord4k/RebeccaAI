import Foundation
import RebeccAICore

@MainActor
final class ToolServices: ObservableObject {
    @Published var entries: [ToolLogEntry] = []
    @Published var status = ""
    @Published var logError = ""
    @Published var busy = false
    @Published var stressLabel = "Нагрузка: нет данных"
    @Published var stressDetails = ""
    @Published var stressLevel: Int?
    @Published var quietStatus = ""
    @Published var interfaceGlitch: CGFloat = 0
    @Published var runningContextTokens: Int?
    @Published var runningContextModelName: String?
    @Published var modelCapabilities: ModelCapabilities?
    @Published var lastLoadedModels: [OllamaLoadedModel] = []
    @Published var characterPalette: CharacterPalette?
    @Published var characterAssetsURL: URL?
    @Published var characterDisplayName: String?
    @Published var registryDiagnostics: [String] = []
    private let log: ToolLog
    private let runner: ToolRunner
    let approvals: ApprovalCoordinator
    let reminders: ReminderService
    let tasks: TaskService
    private let auditWarnings: AuditWarnings
    private let model: OllamaClient
    private let capabilityResolver: ModelCapabilityResolver
    private let coordinator: OllamaCoordinator
    private var task: Task<Void, Never>?
    @Published var settings: Settings?
    var onPoseChange: ((CharacterPose) -> Void)?
    var previewPhrase: (() -> Void)?
    var characterIdentity: String?
    var speechStyle: String?
    var conversationGuidance: String?
    var dialogueExamples: [CharacterDialogueExample]?

    init(logFile: URL? = nil) {
        let model: OllamaClient
        if let created = try? OllamaClient() {
            model = created
        } else {
            NSLog("RebeccAI: local Ollama client initialization failed; using a recoverable transport.")
            model = OllamaClient(trustedTransport: LocalOllamaTransport())
        }
        self.model = model
        self.capabilityResolver = ModelCapabilityResolver(provider: model)
        self.coordinator = OllamaCoordinator(model: model)
        let log = ToolLog(file: logFile ?? AppStoragePaths.file("tool-log.json"))
        self.log = log
        let warnings = AuditWarnings()
        auditWarnings = warnings
        let approvals = ApprovalCoordinator()
        self.approvals = approvals
        self.reminders = ReminderService(
            store: ReminderStore(file: AppStoragePaths.file("reminders.json"))
        )
        self.tasks = TaskService(
            store: TaskStore(file: AppStoragePaths.file("tasks.json")),
            journal: TaskOperationJournal(file: AppStoragePaths.file("task-operations.json"))
        )
        let registry = ToolRegistry.builtins
        registryDiagnostics = registry.diagnostics
        runner = ToolRunner(registry: registry, approver: approvals, audit: MemoryAudit(downstream: log),
                            auditFailure: { succeeded, error in await warnings.record(succeeded: succeeded, error: error) })
        Task { await refresh() }
    }

    func refresh() async {
        do { entries = try await log.entries().reversed(); logError = "" }
        catch { logError = "Не удалось прочитать журнал: \(error.localizedDescription)" }
    }

    func modelStatus() async -> HUDOllamaStatus {
        guard let settings else {
            runningContextTokens = nil; runningContextModelName = nil; modelCapabilities = nil
            return .unknown
        }
        let name = settings.model.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let capabilities = await capabilityResolver.capabilities(for: name, force: true)
        guard self.settings?.model.name == settings.model.name else {
            lastLoadedModels = []
            runningContextTokens = nil; runningContextModelName = nil; modelCapabilities = nil
            return .unknown
        }
        modelCapabilities = capabilities
        do {
            let models = try await model.runningModels()
            lastLoadedModels = models
            if let runtime = OllamaClient.selected(models, name: name) {
                runningContextTokens = runtime.contextTokens
                runningContextModelName = settings.model.name
                return .loaded
            }
            runningContextTokens = nil
            runningContextModelName = nil
            return .unloaded
        }
        catch OllamaError.unavailable { runningContextTokens = nil; runningContextModelName = nil; return .offline }
        catch OllamaError.timeout { runningContextTokens = nil; runningContextModelName = nil; return .offline }
        catch { runningContextTokens = nil; runningContextModelName = nil; return .unknown }
    }

    func start(name: String, arguments: [String: ToolValue]) {
        start(name: name, arguments: arguments, source: .ui)
    }

    func startSelectedApplication(arguments: [String: ToolValue]) {
        start(name: "open_app_choice", arguments: arguments, source: .userSelection)
    }
    func startSelectedWebsite(address: String, fromHistory: Bool) {
        start(name: "open_url", arguments: ["url": .string(address)], source: fromHistory ? .historySelection : .userSelection)
    }

    private func start(name: String, arguments: [String: ToolValue], source: ToolSource) {
        guard !busy, task == nil else { return }
        onPoseChange?(.thinking)
        task = Task { await invoke(name: name, arguments: arguments, source: source); task = nil }
    }

    func cancel() { task?.cancel() }

    func clearLog() async throws {
        try await log.clear()
        await refresh()
    }

    func exportLog(to url: URL) async throws {
        try await log.export(to: url)
    }

    func unloadModel() async throws {
        try await coordinator.unloadNow()
        lastLoadedModels = []
    }

    func select(name: String, arguments: [String: ToolValue], source: ToolSource,
                onToolEvent: @escaping @Sendable (ChatToolEvent) async -> Void) async throws -> ToolValue {
        guard !busy else { throw ToolRunnerError.busy }
        busy = true
        defer { busy = false }
        let options = settings?.model ?? ModelSettings()
        let reported = ReportedToolRunner(runner: runner, report: onToolEvent)
        let value = try await reported.invoke(name: name, arguments: arguments, source: source, context: makeContext(options: options))
        await collectAuditWarning()
        return value
    }

    private func makeContext(options: ModelSettings, timeoutSeconds: Int? = nil) -> ToolContext {
        let timeout = timeoutSeconds ?? options.toolTimeoutSeconds
        return ToolContext(system: SystemAdapter(), files: SpotlightAdapter(), desktopFiles: DesktopFileAdapter(),
                           desktopLinks: DesktopLinkAdapter(),
                           siteAliases: settings?.effectiveSiteAliases ?? Settings().effectiveSiteAliases,
                           applicationTargets: ApplicationTargetAdapter(), obsidian: settings?.obsidian,
                           shell: ShellExecutor(timeoutSeconds: timeout),
                           allowReadOnlyShell: settings?.allowReadOnlyShellWithoutConfirmation ?? false,
                           toolTimeoutSeconds: timeout,
                           browserHistory: settings?.browserHistoryEnabled == true ? BrowserHistoryReader() : nil,
                           reminders: reminders, tasks: tasks)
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
        var resolvedOptions = settings?.model ?? ModelSettings()
        resolvedOptions.capabilities = await capabilityResolver.capabilities(for: resolvedOptions.name)
        modelCapabilities = resolvedOptions.capabilities
        let budget = ModelBudget.resolve(settings: resolvedOptions, capabilities: resolvedOptions.capabilities)
        resolvedOptions.contextTokens = budget.contextTokens
        resolvedOptions.numPredictChat = budget.numPredictChat
        resolvedOptions.numPredictAction = budget.numPredictAction
        let options = resolvedOptions
        let context = makeContext(options: options)
            .withReminderTarget(ReminderHistoryTarget.last(in: history))
        do {
            onStatus("Обрабатываю запрос…")
            let warningBox = MemoryWarningBox { message in await onMemoryUnavailable(message) }
            let warningHandler: @Sendable (String) -> Void = { message in
                Task { await warningBox.report(message) }
            }
            let memory = MemoryService(store: MemoryStore(file: AppStoragePaths.file("memory.json")))
            let memoryModel = MemoryAwareModel(underlying: model, memory: memory, currentText: text,
                                               onUnavailable: warningHandler)
            let loop = ToolLoop(model: memoryModel, runner: ReportedToolRunner(runner: runner, report: onToolEvent,
                                                                              confirmed: onTargetConfirmed))
            let style = speechStyle
            let guidance = conversationGuidance
            let examples = dialogueExamples
            let personaEnabled = settings?.conversationPersonaEnabled ?? true
            let userName = try await memory.resolvedAddress(legacyNames: settings?.userNames ?? [],
                                                            onUnavailable: warningHandler)
            let result = try await coordinator.run(settings: options) {
                try await loop.run(text: text, history: history, summary: summary, settings: options, context: context,
                                   targetLedger: targetLedger, speechStyle: style, identity: characterIdentity, userName: userName,
                                   intent: intent, task: task, conversationGuidance: guidance, dialogueExamples: examples, personaEnabled: personaEnabled, attachments: attachments, thinkingOverride: thinkingOverride, onThinking: onThinking, onDelta: onDelta, onEstimate: { estimate in
                    await onEstimate(estimate, options.contextTokens, options.name)
                }, onContextPlan: onContextPlan, onTelemetry: onTelemetry, onProgress: onProgress, onChoice: onChoice)
            }
            await collectAuditWarning()
            return result
        } catch {
            await recordDiagnostic(error)
            await collectAuditWarning()
            throw error
        }
    }

    /// Tool-free summary call used by C2 compaction. The summary text is
    /// derived data; permissions and effects never come from this result.
    func summarizeConversation(oldSummary: ConversationSummaryRecord?,
                               turns: [ConversationTurnRecord],
                               alreadyCoveredTurnIDs: [UUID],
                               budget: ContextBudget,
                               settings: ModelSettings,
                               deadline: Date,
                               maxSummaryTokens: Int? = nil) async throws -> ConversationSummaryRecord {
        let model = self.model
        let coordinator = self.coordinator
        return try await ContextSummarizer.summarize(
            oldSummary: oldSummary, turns: turns,
            alreadyCoveredTurnIDs: alreadyCoveredTurnIDs,
            budget: budget, settings: settings, deadline: deadline,
            maxTranscriptCharacters: max(3_000, settings.contextTokens * 3 / 2),
            maxSummaryTokens: maxSummaryTokens,
            generate: { messages, summarySettings in
                try await coordinator.run(settings: summarySettings) {
                    try await model.chat(messages: messages, tools: [], settings: summarySettings)
                }
            }
        )
    }

    /// Neutral, single-turn translation. No persona, memory, chat history or
    /// tools: the selection is data and the model only translates it.
    func translateSelection(_ snapshot: SelectionSnapshot) async throws -> SelectionTranslation {
        guard var options = settings?.model else {
            throw SelectionTranslationError.unavailable("настройки не загружены")
        }
        options.capabilities = await capabilityResolver.capabilities(for: options.name)
        let budget = ModelBudget.resolve(settings: options, capabilities: options.capabilities)
        let plan: SelectionTranslationPlan
        do {
            plan = try SelectionTranslator.plan(text: snapshot.text, settings: options,
                                                contextTokens: budget.contextTokens)
        } catch let error as SelectionTranslationError {
            throw error
        } catch {
            throw SelectionTranslationError.unavailable(error.localizedDescription)
        }

        let started = Date()
        do {
            if ProcessInfo.processInfo.environment["REBECCAI_FORCE_BUSY"] == "1" {
                throw CoordinatorError.busy
            }
            var requestSettings = plan.settings
            if let raw = ProcessInfo.processInfo.environment["REBECCAI_TRANSLATION_TIMEOUT"],
               let seconds = Int(raw), AgentLimits.timeoutRange.contains(seconds) {
                requestSettings.requestTimeoutSeconds = seconds
            }
            if let raw = ProcessInfo.processInfo.environment["REBECCAI_TRANSLATION_MAX_TOKENS"],
               let tokens = Int(raw), (1...4096).contains(tokens) {
                requestSettings.numPredict = tokens
            }
            let finalSettings = requestSettings
            let response = try await coordinator.run(settings: finalSettings) {
                try await model.chat(messages: plan.messages, tools: [], settings: finalSettings)
            }
            let translated = try SelectionTranslator.validate(reply: response.content,
                                                              isTruncated: response.truncated)
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            NSLog("S7 translation: target=%@ sourceChars=%d chars=%d ms=%d",
                  plan.target.shortCode, snapshot.text.count, translated.count, elapsed)
            return SelectionTranslation(source: snapshot.text, text: translated,
                                        target: plan.target, appName: snapshot.appName,
                                        bundleID: snapshot.bundleID)
        } catch let error as SelectionTranslationError {
            throw error
        } catch CoordinatorError.busy {
            throw SelectionTranslationError.busy
        } catch let error as OllamaError {
            switch error {
            case .unavailable: throw SelectionTranslationError.offline
            case .timeout: throw SelectionTranslationError.timeout
            case .modelNotFound: throw SelectionTranslationError.modelNotFound
            default: throw SelectionTranslationError.unavailable(error.localizedDescription)
            }
        } catch {
            throw SelectionTranslationError.unavailable(error.localizedDescription)
        }
    }

    func recordDiagnostic(_ error: any Error) async {
        let id = UUID()
        if (try? await log.begin(id: id, name: "chat_diagnostic", source: .llm, arguments: [:])) != nil {
            try? await log.finish(id: id, result: .failure(error))
        }
    }

    private func invoke(name: String, arguments: [String: ToolValue], source: ToolSource) async {
        busy = true
        status = "Выполняется…"
        defer { busy = false }
        do {
            let timeout = settings?.model.toolTimeoutSeconds ?? AgentLimits.defaultTimeoutSeconds
            let result = try await runner.invoke(name: name, arguments: arguments, source: source,
                                                 context: makeContext(options: settings?.model ?? ModelSettings(), timeoutSeconds: timeout))
            status = ToolResultText.render(name: name, value: result)
            onPoseChange?(.pleased)
        } catch ToolRunnerError.denied {
            status = "Действие отменено."
            onPoseChange?(.idle)
        } catch is CancellationError {
            status = "Действие отменено."
            onPoseChange?(.idle)
        } catch {
            status = "Не удалось выполнить действие: \(error.localizedDescription)"
            onPoseChange?(.error)
        }
        await collectAuditWarning()
        if !logError.isEmpty { status += "\n" + logError }
    }

    private func collectAuditWarning() async {
        await refresh()
        if let warning = await auditWarnings.take() {
            let prefix = warning.succeeded ? "Действие выполнено, но" : "Действие завершилось, но"
            let message = "\(prefix) результат не удалось записать в журнал: \(warning.error)"
            logError = message
        }
    }
}

private actor AuditWarnings {
    private var warning: (succeeded: Bool, error: String)?
    func record(succeeded: Bool, error: String) { warning = (succeeded, error) }
    func take() -> (succeeded: Bool, error: String)? { defer { warning = nil }; return warning }
}

extension ToolServices {
    func resolvedAddress() async -> String? {
        let memory = MemoryService(store: MemoryStore(file: AppStoragePaths.file("memory.json")))
        return try? await memory.resolvedAddress(legacyNames: settings?.userNames ?? [])
    }

    func memoryChat(text: String, hasAttachments: Bool, task: ToolTaskState? = nil) async throws -> ToolLoopResult? {
        let memory = MemoryService(store: MemoryStore(file: AppStoragePaths.file("memory.json")))
        let result = try await MemoryChatBridge(runner: runner, memory: memory)
            .respond(text: text, hasAttachments: hasAttachments, task: task)
        await collectAuditWarning()
        return result
    }
}

extension ToolServices {
    func manageMemory(_ intent: MemoryIntent, revision: Int? = nil) async throws -> ToolValue {
        let memory = MemoryService(store: MemoryStore(file: AppStoragePaths.file("memory.json")))
        let name: String
        switch intent {
        case .show: name = "memory_state"
        case .editRecord: name = "memory_update"
        case .forgetRecord: name = "memory_forget"
        case .setEnabled: name = "memory_toggle"
        case .clear: name = "memory_clear"
        default: throw MemoryToolError.unauthorized
        }
        let context = ToolContext(memory: memory, memoryIntent: intent, memoryExpectedRevision: revision)
        let value = try await runner.invoke(name: name, arguments: [:], source: .userSelection, context: context)
        await collectAuditWarning()
        return value
    }
}

private actor MemoryWarningBox {
    private var reported = false
    private let handler: @Sendable (String) async -> Void

    init(handler: @escaping @Sendable (String) async -> Void) {
        self.handler = handler
    }

    func report(_ message: String) async {
        guard !reported else { return }
        reported = true
        await handler(message)
    }
}
