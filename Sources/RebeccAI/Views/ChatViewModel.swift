import Foundation
import RebeccAICore

struct ChatLine: Identifiable {
    let id = UUID()
    let role: String
    let text: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var input = ""
    @Published var lines: [ChatLine] = []
    @Published var message = ""
    @Published var busy = false
    private let services: ToolServices
    private var history = ConversationHistory()
    private var task: Task<Void, Never>?

    init(services: ToolServices) { self.services = services }
    func send() {
        guard !busy else { return }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        do { try ConversationHistory.validateUserText(text) }
        catch { message = error.localizedDescription; return }
        input = ""
        lines.append(ChatLine(role: "Вы", text: text))
        if lines.count > 24 { lines.removeFirst(lines.count - 24) }
        message = "Обрабатываю запрос…"
        busy = true
        services.onPoseChange?(.thinking)
        task = Task {
            defer { busy = false; task = nil }
            do {
                let response = try await services.chat(text: text, history: history)
                lines.append(ChatLine(role: "Ответ", text: response.reply))
                if lines.count > 24 { lines.removeFirst(lines.count - 24) }
                do { try history.append(response.turn); message = services.logError }
                catch { message = "Ответ получен, но этот ход не сохранён в истории: \(error.localizedDescription)" }
                services.onPoseChange?(.speaking)
            } catch is CancellationError {
                message = "Запрос остановлен. Если были подтверждены действия, проверьте журнал."
                services.onPoseChange?(.idle)
            } catch {
                message = error.localizedDescription
                if !services.logError.isEmpty { message += "\n" + services.logError }
                services.onPoseChange?(.error)
            }
        }
    }
    func cancel() { task?.cancel() }
}
