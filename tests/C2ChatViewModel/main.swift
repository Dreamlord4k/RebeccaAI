import Foundation
import RebeccAICore

enum ChatToolEvent: Sendable {
    case started(UUID, String)
    case finished(UUID, PresentationResult)
}

@MainActor final class ToolServices {
    enum Mode { case success, timeout, lateSuccess }
    var mode = Mode.success
    var settings: Settings?
    var status = ""
    var busy = false
    var logError = ""
    var onPoseChange: ((CharacterPose) -> Void)?
    var invocations = 0

    func memoryChat(text: String, hasAttachments: Bool, task: ToolTaskState? = nil) async throws -> ToolLoopResult? {
        nil
    }

    func chat(text: String, history: ConversationHistory, intent: RequestIntent? = nil,
              task: ToolTaskState? = nil,
              attachments: [ChatAttachment] = [],
              thinkingOverride: ThinkingMode? = nil,
              onThinking: @escaping @Sendable (ThinkingDecision) async -> Void = { _ in },
              onStatus: @MainActor (String) -> Void = { _ in },
              onMemoryUnavailable: @escaping @Sendable (String) async -> Void = { _ in },
              onDelta: @escaping @Sendable (String) async -> Void = { _ in },
              onToolEvent: @escaping @Sendable (ChatToolEvent) async -> Void = { _ in },
              onEstimate: @escaping @Sendable (Int, Int, String) async -> Void = { _, _, _ in },
              onTelemetry: @escaping @Sendable (OllamaTelemetry) async -> Void = { _ in },
              onProgress: @escaping @Sendable () async -> Void = {},
              onChoice: (@Sendable (PendingChoice, [String]) async throws -> ToolValue)? = nil) async throws -> ToolLoopResult {
        invocations += 1
        if mode == .timeout { throw OllamaError.timeout }
        if mode == .lateSuccess {
            try? await Task.sleep(for: .milliseconds(300))
        }
        return ToolLoopResult(reply: "Ответ: \(text)", turn: [
            OllamaMessage(role: "user", content: text),
            OllamaMessage(role: "assistant", content: "Ответ: \(text)"),
        ])
    }

    func recordDiagnostic(_ error: any Error) async {}
    func cancel() {}
    func select(name: String, arguments: [String: ToolValue], source: ToolSource,
                onToolEvent: @escaping @Sendable (ChatToolEvent) async -> Void) async throws -> ToolValue {
        .null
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
    }
}
