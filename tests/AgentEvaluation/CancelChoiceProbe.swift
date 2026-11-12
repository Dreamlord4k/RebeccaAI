import Foundation
import Combine
import RebeccAICore

enum ChatToolEvent: Sendable {
    case started(UUID, String)
    case finished(UUID, PresentationResult)
}

@MainActor final class ToolServices {
    let tasks = TaskService(store: TaskStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("rebeccai-test-tasks-\(UUID().uuidString).json")))

    var onPoseChange: ((CharacterPose) -> Void)?
    var logError = ""
    var status = ""
    var busy = false
    var dispatches: [String] = []
    var settings: Settings?
    var thinkingOverride: ThinkingMode?
    func memoryChat(text: String, hasAttachments: Bool, task: ToolTaskState? = nil) async throws -> ToolLoopResult? { nil }
    func chat(text: String, history: ConversationHistory, summary: ContextSummary? = nil, intent: RequestIntent? = nil,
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
              onChoice: (@Sendable (PendingChoice, [String]) async throws -> ToolValue)? = nil) async throws -> ToolLoopResult { throw ConversationError.invalidTurn }
    func recordDiagnostic(_ error: any Error) async {}
    func summarizeConversation(oldSummary: ConversationSummaryRecord?,
                               turns: [ConversationTurnRecord],
                               alreadyCoveredTurnIDs: [UUID],
                               budget: ContextBudget,
                               settings: ModelSettings,
                               deadline: Date,
                               maxSummaryTokens: Int? = nil) async throws -> ConversationSummaryRecord {
        ConversationSummaryRecord(text: "Тестовая сводка",
                                  coveredTurnIDs: alreadyCoveredTurnIDs + turns.map(\.id),
                                  estimatedTokens: 5)
    }
    func cancel() {}
    func startSelectedWebsite(address: String, fromHistory: Bool) { dispatches.append(address) }
    func startSelectedApplication(arguments: [String: ToolValue]) {}
    func select(name: String, arguments: [String: ToolValue], source: ToolSource,
                onToolEvent: @escaping @Sendable (ChatToolEvent) async -> Void) async throws -> ToolValue {
        dispatches.append(name)
        return .object(["status": .string("dispatched")])
    }
}
@main struct CancelChoiceProbe {
    @MainActor static func main() async {
        let services = ToolServices(), chat = ChatViewModel(services: services)
        let candidate = TargetCandidate(id: "one", label: "курс", kind: .website, source: .browserHistory, address: "https://example.com/one")
        chat.websiteChoice = WebsiteChoiceRequired(name: "курс", candidates: [candidate])
        chat.websiteAddress = candidate.address; chat.rememberWebsite = true
        var saves = 0
        chat.saveSiteAlias = { _, _ in saves += 1 }
        chat.cancelWebsite()
        await Task.yield()
        let cancelled = chat.websiteChoice == nil
        let cancelledMessage = chat.message
        services.status = "Сайт открыт: https://example.com"
        chat.input = "Привет"
        chat.send()
        let statusRecorded = chat.lines.first?.text == "Сайт открыт: https://example.com" && services.status.isEmpty
        chat.cancel()
        let output: ToolValue = .object(["cancelled": .boolean(cancelled), "message": .string(cancelledMessage), "dispatches": .array(services.dispatches.map(ToolValue.string)), "saves": .integer(saves), "statusRecorded": .boolean(statusRecorded)])
        if let data = try? JSONEncoder().encode(output) { print(String(decoding: data, as: UTF8.self)) }
    }
}
