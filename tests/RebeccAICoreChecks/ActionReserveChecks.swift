import Foundation
import RebeccAICore

private actor ActionReserveModel: OllamaChatting {
    var requests = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        return OllamaMessage(role: "assistant", content: "Принято.")
    }
}

private struct ActionReserveRunner: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue { .null }
}

/// Regression for C2.07: a feature-rich action prompt without a summary must not
/// be blocked by a summary reservation that does not exist yet.
func actionReserveChecks() async -> [(String, Bool)] {
    var history = ConversationHistory()
    try? history.append([
        OllamaMessage(role: "user", content: "привет"),
        OllamaMessage(role: "assistant", content: "ответ"),
    ])
    var settings = ModelSettings()
    settings.contextTokens = 8192
    settings.numPredictChat = 512
    settings.numPredictAction = 2048
    let model = ActionReserveModel()
    do {
        let result = try await ToolLoop(model: model, runner: ActionReserveRunner()).run(
            text: "поставь напоминание на завтра в 9", history: history,
            settings: settings, context: ToolContext()
        )
        let requests = await model.requests
        return [("action request is not blocked by an unused summary reserve",
                 result.reply.isEmpty == false && requests > 0)]
    } catch ConversationError.recentReserve {
        return [("action request is not blocked by an unused summary reserve", false)]
    } catch {
        // A model/action failure is not the reserve regression this check covers.
        let requests = await model.requests
        return [("action request is not blocked by an unused summary reserve", requests > 0)]
    }
}
