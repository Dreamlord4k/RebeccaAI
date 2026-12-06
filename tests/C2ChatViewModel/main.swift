import Foundation
import RebeccAICore

enum ChatToolEvent: Sendable {
    case started(UUID, String)
    case finished(UUID, PresentationResult)
}

@MainActor final class ToolServices {
    let tasks = TaskService(store: TaskStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("rebeccai-test-tasks-\(UUID().uuidString).json")))

    enum Mode { case success, timeout, lateSuccess, pendingTask }
    var mode = Mode.success
    var settings: Settings?
    var status = ""
    var busy = false
    var logError = ""
    var onPoseChange: ((CharacterPose) -> Void)?
    var invocations = 0
    var emitCompaction = false
    var turnTextSize = 0
    var estimateSystemTokens = 900
    var estimateCurrentTokens = 100
    var summarizeDelay = 0
    var summarizeCalls = 0
    var selectCalls = 0
    var receivedTask: ToolTaskState?

    func memoryChat(text: String, hasAttachments: Bool, task: ToolTaskState? = nil) async throws -> ToolLoopResult? {
        nil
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
        receivedTask = task
        if mode == .timeout { throw OllamaError.timeout }
        if mode == .lateSuccess {
            try? await Task.sleep(for: .milliseconds(300))
        }
        if emitCompaction {
            await onContextPlan(ContextEstimate(
                contextTokens: 4096, availableInput: 3174, outputReserve: 512,
                systemTokens: estimateSystemTokens, toolsTokens: 0, currentTokens: estimateCurrentTokens,
                summaryTokens: 0, recentTokens: 100, totalTokens: 1100,
                fullPromptTokens: 3000, compactionTrigger: 2539,
                includedTurns: 1, omittedTurns: 0, summaryUsed: false, warning: nil
            ))
        }
        if mode == .pendingTask {
            let pending = ToolTaskState(
                originalText: "Создай файл /tmp/c2.txt", effects: [.fileWrite],
                filePaths: ["/tmp/c2.txt"], completed: ["read_text — /tmp/c2.txt"],
                operations: [TaskOperation(signature: "read_text:/tmp/c2.txt", tool: "read_text",
                                           target: "/tmp/c2.txt", state: .confirmed)],
                pending: .path(.file)
            )
            let reply = turnTextSize > 0
                ? String(repeating: "x", count: turnTextSize)
                : "Уточни путь."
            return ToolLoopResult(reply: reply, turn: [
                OllamaMessage(role: "user", content: text),
                OllamaMessage(role: "assistant", content: reply),
            ], pending: pending, completed: ["read_text — /tmp/c2.txt"])
        }
        let reply = turnTextSize > 0
            ? String(repeating: "x", count: turnTextSize)
            : "Ответ: \(text)"
        return ToolLoopResult(reply: reply, turn: [
            OllamaMessage(role: "user", content: text),
            OllamaMessage(role: "assistant", content: reply),
        ])
    }


    func summarizeConversation(oldSummary: ConversationSummaryRecord?,
                               turns: [ConversationTurnRecord],
                               alreadyCoveredTurnIDs: [UUID],
                               budget: ContextBudget,
                               settings: ModelSettings,
                               deadline: Date,
                               maxSummaryTokens: Int? = nil) async throws -> ConversationSummaryRecord {
        summarizeCalls += 1
        if summarizeDelay > 0 {
            try await Task.sleep(for: .milliseconds(summarizeDelay))
        }
        return ConversationSummaryRecord(text: "Тестовая сводка",
                                         coveredTurnIDs: alreadyCoveredTurnIDs + turns.map(\.id),
                                         estimatedTokens: 5)
    }
    func recordDiagnostic(_ error: any Error) async {}
    func cancel() {}
    func select(name: String, arguments: [String: ToolValue], source: ToolSource,
                onToolEvent: @escaping @Sendable (ChatToolEvent) async -> Void) async throws -> ToolValue {
        selectCalls += 1
        return .null
    }
}

@main struct Checks {
    @MainActor static func waitUntil(_ predicate: () -> Bool, timeout: Int = 400) async throws {
        for _ in 0..<timeout {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        fatalError("timed out waiting for chat state")
    }

    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatViewModel-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(root: root)
        try await store.prepare()
        let services = ToolServices()
        let chat = ChatViewModel(services: services, conversationStore: store)

        chat.input = "Привет"
        chat.send()
        try await waitUntil { !chat.busy && services.invocations == 1 }
        let entries = try await store.list()
        precondition(entries.count == 1, "first turn must create one archive session")
        let firstID = entries[0].id
        precondition(chat.sessionID == firstID, "chat identity must be the archive identity")
        let firstBundle = try await store.loadBundle(firstID)
        precondition(firstBundle.session.turns.count == 1)
        precondition(firstBundle.session.turns[0].complete)
        precondition(firstBundle.session.turns[0].user.content == "Привет")
        precondition(firstBundle.session.turns[0].messages.last?.content == "Ответ: Привет")
        print("PASS: chat persists a complete turn and keeps its identity")

        let restarted = ChatViewModel(services: ToolServices(), conversationStore: ConversationStore(root: root))
        await restarted.restoreArchive()
        try await waitUntil { restarted.sessionID == firstID }
        precondition(restarted.lines.count == 2)
        precondition(restarted.lines[0].text == "Привет" && restarted.lines[0].role == "Вы")
        precondition(restarted.lines[1].text == "Ответ: Привет" && restarted.lines[1].role == "Ответ")
        precondition(restarted.history.turns.count == 1)
        precondition(restarted.lines.allSatisfy { $0.timestamp == firstBundle.session.turns[0].createdAt },
                     "restored message time must come from the saved turn, not the current clock")
        print("PASS: restart restores the newest conversation and its prompt turns")

        restarted.newChat()
        let newID = restarted.sessionID
        precondition(newID != firstID)
        restarted.input = "Второй"
        restarted.send()
        try await waitUntil { !restarted.busy }
        let afterNew = try await store.list()
        precondition(afterNew.count == 2, "new chat must keep the old archived chat")
        let oldAgain = try await store.loadBundle(firstID)
        precondition(oldAgain.session.turns.count == 1)
        precondition(oldAgain.session.turns[0].complete)
        print("PASS: new chat preserves the previous archive")

        await restarted.openConversation(firstID)
        precondition(restarted.sessionID == firstID)
        precondition(restarted.lines.count == 2 && restarted.history.turns.count == 1)
        print("PASS: explicit open switches back to an old chat")

        await restarted.deleteConversation(firstID)
        let afterDelete = try await store.list()
        precondition(afterDelete.count == 1 && afterDelete[0].id != firstID)
        let deletedBundle = try? await store.loadBundle(firstID)
        precondition(deletedBundle == nil)
        print("PASS: explicit delete removes only the selected chat")

        // A request that starts and fails leaves a visible incomplete turn,
        // but it is not restored as a completed prompt turn.
        let partialRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatPartial-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: partialRoot) }
        let partialStore = ConversationStore(root: partialRoot)
        let partialServices = ToolServices()
        partialServices.mode = .timeout
        let partialChat = ChatViewModel(services: partialServices, conversationStore: partialStore)
        partialChat.input = "Начало"
        partialChat.send()
        try await waitUntil { !partialChat.busy }
        let partialEntries = try await partialStore.list()
        precondition(partialEntries.count == 1)
        let partial = try await partialStore.loadBundle(partialEntries[0].id)
        precondition(partial.session.turns.count == 1 && !partial.session.turns[0].complete)
        let partialRestart = ChatViewModel(services: ToolServices(), conversationStore: partialStore)
        await partialRestart.restoreArchive()
        try await waitUntil { partialRestart.sessionID == partialEntries[0].id }
        precondition(partialRestart.lines.count == 1)
        precondition(partialRestart.lines[0].text == "Начало")
        precondition(partialRestart.history.turns.isEmpty)
        print("PASS: failed request keeps a visible incomplete turn without prompt history")

        // A late response from the previous chat cannot finish a turn in the new chat.
        let lateRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatLate-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: lateRoot) }
        let lateStore = ConversationStore(root: lateRoot)
        let lateServices = ToolServices()
        lateServices.mode = .lateSuccess
        let lateChat = ChatViewModel(services: lateServices, conversationStore: lateStore)
        lateChat.input = "Старый"
        lateChat.send()
        try await waitUntil { lateServices.invocations == 1 }
        let lateID = lateChat.sessionID
        lateChat.newChat()
        let freshID = lateChat.sessionID
        try await Task.sleep(for: .milliseconds(450))
        let lateBundle = try await lateStore.loadBundle(lateID)
        precondition(lateBundle.session.turns.count == 1 && !lateBundle.session.turns[0].complete)
        precondition(lateChat.sessionID == freshID)
        print("PASS: late response cannot mutate a newer chat")

        // A triggered compaction writes a replaced summary and a visible notice.
        let compactRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatCompact-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: compactRoot) }
        let compactStore = ConversationStore(root: compactRoot)
        let compactServices = ToolServices()
        compactServices.emitCompaction = true
        compactServices.turnTextSize = 4_000
        let compactChat = ChatViewModel(services: compactServices, conversationStore: compactStore)
        compactChat.input = "Первый"
        compactChat.send()
        try await waitUntil { !compactChat.busy }
        compactChat.input = "Второй"
        compactChat.send()
        try await waitUntil { !compactChat.busy }
        let compactBundle = try await compactStore.loadBundle(compactChat.sessionID)
        precondition(compactServices.summarizeCalls == 1)
        precondition(compactBundle.session.summary?.text == "Тестовая сводка")
        precondition(compactBundle.session.summarizedTurnCount == 1)
        precondition(compactBundle.session.turns.count == 2)
        precondition(compactChat.contextNotice?.contains("сокращён") == true)
        precondition(compactChat.currentSummary?.text == "Тестовая сводка")
        print("PASS: compaction replaces the summary and keeps the archive")

        // The full summary cap may not fit, but a short summary still has room;
        // compaction must not be disabled by the maximum cap.
        let tightRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatTightCompact-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tightRoot) }
        let tightStore = ConversationStore(root: tightRoot)
        let tightServices = ToolServices()
        tightServices.emitCompaction = true
        tightServices.turnTextSize = 4_000
        tightServices.estimateSystemTokens = 2_300
        tightServices.estimateCurrentTokens = 200
        let tightChat = ChatViewModel(services: tightServices, conversationStore: tightStore)
        tightChat.input = "Первый"
        tightChat.send()
        try await waitUntil { !tightChat.busy }
        tightChat.input = "Второй"
        tightChat.send()
        try await waitUntil { !tightChat.busy }
        let tightBundle = try await tightStore.loadBundle(tightChat.sessionID)
        precondition(tightServices.summarizeCalls == 1)
        precondition(tightBundle.session.summary?.text == "Тестовая сводка")
        print("PASS: compaction uses available summary room when the cap is too large")

        // A summary that finishes after New Chat must not touch the old chat.
        let raceRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatSummaryRace-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: raceRoot) }
        let raceStore = ConversationStore(root: raceRoot)
        let raceServices = ToolServices()
        raceServices.emitCompaction = true
        raceServices.turnTextSize = 4_000
        raceServices.summarizeDelay = 300
        let raceChat = ChatViewModel(services: raceServices, conversationStore: raceStore)
        raceChat.input = "Первый"
        raceChat.send()
        try await waitUntil { !raceChat.busy }
        raceChat.input = "Второй"
        raceChat.send()
        try await waitUntil { raceServices.summarizeCalls == 1 }
        let oldID = raceChat.sessionID
        raceChat.newChat()
        let freshNewID = raceChat.sessionID
        try await Task.sleep(for: .milliseconds(450))
        let oldBundle = try await raceStore.loadBundle(oldID)
        precondition(oldBundle.session.summary == nil)
        precondition(raceChat.sessionID == freshNewID)
        print("PASS: late summary cannot mutate a newer chat")

        // Exact R1 state survives compaction; a continuation uses that state and
        // no tool effect is replayed by summarization.
        let exactRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatExact-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: exactRoot) }
        let exactStore = ConversationStore(root: exactRoot)
        let exactServices = ToolServices()
        exactServices.emitCompaction = true
        exactServices.turnTextSize = 4_000
        exactServices.mode = .pendingTask
        let exactChat = ChatViewModel(services: exactServices, conversationStore: exactStore)
        exactChat.input = "Создай файл"
        exactChat.send()
        try await waitUntil { !exactChat.busy }
        precondition(exactChat.pendingTask != nil)
        exactChat.input = "Файл /tmp/c2.txt"
        exactChat.send()
        try await waitUntil { !exactChat.busy }
        precondition(exactServices.summarizeCalls == 1)
        precondition(exactChat.pendingTask != nil)
        precondition(exactChat.pendingTask?.operations.first?.state == .confirmed)
        precondition(exactChat.pendingTask?.completed == ["read_text — /tmp/c2.txt"])
        precondition(exactChat.message.contains("Контекст сокращён"))
        precondition(exactServices.selectCalls == 0)
        exactChat.input = "Продолжай"
        exactChat.send()
        try await waitUntil { !exactChat.busy }
        precondition(exactServices.receivedTask != nil)
        precondition(exactServices.receivedTask?.operations.first?.state == .confirmed)
        precondition(exactServices.selectCalls == 0)
        print("PASS: exact R1 continuation survives compaction without replaying effects")

        exactChat.newChat()
        precondition(exactChat.pendingTask == nil)
        precondition(exactChat.contextNotice == nil)
        print("PASS: new chat resets exact context state")

        // Retention: cleanup never removes the current chat; opening marks
        // lastOpenedAt so an old chat is protected on the next run.
        let retentionRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatRetention-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: retentionRoot) }
        let retentionStore = ConversationStore(root: retentionRoot)
        let oldDate = Date().addingTimeInterval(-8 * 24 * 60 * 60)
        let oldSession = try await retentionStore.create(title: "Старый", now: oldDate)
        let retentionServices = ToolServices()
        let retentionChat = ChatViewModel(services: retentionServices, conversationStore: retentionStore)
        retentionChat.input = "Текущий"
        retentionChat.send()
        try await waitUntil { !retentionChat.busy }
        let currentID = retentionChat.sessionID
        let preview = await retentionChat.retentionPreview(.sevenDays)
        let cleanup = await retentionChat.cleanupOldConversations(.sevenDays)
        let remaining = try await retentionStore.list()
        precondition(preview?.count == 1)
        precondition(cleanup?.deletedCount == 1)
        precondition(remaining.count == 1 && remaining[0].id == currentID)
        let opened = try await retentionStore.create(title: "Открытый", now: oldDate)
        await retentionChat.openConversation(opened.id)
        let marked = try await retentionStore.load(opened.id)
        precondition(marked.lastOpenedAt != nil)
        precondition(abs(marked.updatedAt.timeIntervalSince1970 - oldDate.timeIntervalSince1970) < 1)
        print("PASS: retention keeps the current chat and marks opened chats")

        // Startup cleanup happens before the newest chat is opened.
        let startupRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI/C2ChatRetentionStart-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: startupRoot) }
        let startupStore = ConversationStore(root: startupRoot)
        let expired = try await startupStore.create(
            title: "Просрочен", now: Date().addingTimeInterval(-8 * 24 * 60 * 60))
        let recent = try await startupStore.create(title: "Свежий", now: Date())
        let startupServices = ToolServices()
        var startupSettings = Settings()
        startupSettings.historyRetention = .sevenDays
        startupServices.settings = startupSettings
        let startupChat = ChatViewModel(services: startupServices, conversationStore: startupStore)
        await startupChat.restoreArchive()
        let startupList = try await startupStore.list()
        let expiredGone = (try? await startupStore.load(expired.id)) == nil
        precondition(expiredGone)
        precondition(startupList.contains { $0.id == recent.id })
        precondition(startupChat.conversationError == nil)
        print("PASS: startup retention cleanup runs before opening the newest chat")
    }
}
