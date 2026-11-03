import Foundation
import Combine
import RebeccAICore

enum ChatToolEvent: Sendable {
    case started(UUID, String)
    case finished(UUID, String, String)
}

@MainActor final class ToolServices {
    enum Mode { case partialFailure, toolFailure, cancellable, cancelledPartial }
    var mode = Mode.partialFailure
    var settings: Settings?
    var status = ""
    var busy = false
    var logError = ""
    var onPoseChange: ((CharacterPose) -> Void)?
    var invocations = 0

    func chat(text: String, history: ConversationHistory, intent: RequestIntent? = nil,
              onStatus: @MainActor (String) -> Void = { _ in },
              onDelta: @escaping @Sendable (String) async -> Void = { _ in },
              onToolEvent: @escaping @Sendable (ChatToolEvent) async -> Void = { _ in },
              onEstimate: @escaping @Sendable (Int, Int, String) async -> Void = { _, _, _ in },
              onTelemetry: @escaping @Sendable (OllamaTelemetry) async -> Void = { _ in }) async throws -> ToolLoopResult {
        invocations += 1
        await onEstimate(123, 2048, "test")
        if mode == .toolFailure {
            let id = UUID()
            await onToolEvent(.started(id, "write_text"))
            await onToolEvent(.finished(id, "write_text", "Ошибка после записи"))
        } else {
            await onDelta("Частичный ответ")
        }
        if mode == .cancellable { try await Task.sleep(for: .seconds(30)) }
        if mode == .cancelledPartial {
            throw PartialExecutionError(completed: ["read_text — /tmp/x"], reason: "Запрос остановлен пользователем.", cancelled: true)
        }
        throw OllamaError.timeout
    }
    func recordDiagnostic(_ error: any Error) async {}
    func startSelectedWebsite(address: String, fromHistory: Bool) {}
    func startSelectedApplication(arguments: [String: ToolValue]) {}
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
        precondition(!chat.canRetry && chat.lines.contains { $0.role == "Инструмент" && $0.text.contains("Ошибка после записи") })
        precondition(services.invocations == 2, "write was retried")

        services.mode = .cancellable
        chat.input = "Расскажи"
        chat.send()
        try await waitUntil { !chat.streamedText.isEmpty }
        chat.cancel()
        try await waitUntil { !chat.busy }
        precondition(chat.streamedText.isEmpty && chat.lines.filter { $0.role == "Ответ (не завершён)" }.count == 2)
        precondition(chat.canRetry && services.invocations == 3)

        services.mode = .cancelledPartial
        chat.input = "Прочитай"
        chat.send()
        try await waitUntil { !chat.busy }
        precondition(!chat.canRetry && chat.message.contains("Запрос остановлен") && chat.message.contains("read_text — /tmp/x"))
        print("PASS: selected-result history, partial stream, cancellation and safe retry")
    }
}
