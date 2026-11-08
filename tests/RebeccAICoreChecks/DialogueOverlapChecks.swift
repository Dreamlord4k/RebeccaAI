import Foundation
import RebeccAICore

private actor OverlapModel: OllamaChatting {
    let responses: [String]
    var requests: [[ToolValue]] = []
    init(_ responses: [String]) { self.responses = responses }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests.append(tools)
        return OllamaMessage(role: "assistant", content: responses[min(requests.count - 1, responses.count - 1)])
    }
}
private actor NoTools: ToolInvoking {
    var count = 0
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue { count += 1; throw ToolRunnerError.unknownTool }
}
func dialogueOverlapChecks() async -> [(String, Bool)] {
    let reference = CharacterDialogueExample(user: "вопрос", assistant: "Смотри как неоновые огни сияют над нашим городом сегодня вечером", technique: "Создай яркий образ города")
    let copied = "Смотри, как неоновые огни сияют над нашим городом сегодня вечером!"
    let fresh = "Город сегодня будто светится изнутри. Пойдём прогуляемся?"
    let runner = NoTools(), model = OverlapModel([copied, fresh])
    var genericSettings = ModelSettings()
    genericSettings.name = "qwen3:8b"
    let result = try? await ToolLoop(model: model, runner: runner).run(text: "Привет", history: ConversationHistory(), settings: genericSettings, context: ToolContext(), dialogueExamples: [reference])
    let requests = await model.requests, calls = await runner.count
    let repeated = OverlapModel([copied, copied])
    var rejected = false
    do { _ = try await ToolLoop(model: repeated, runner: runner).run(text: "Привет", history: ConversationHistory(), settings: genericSettings, context: ToolContext(), dialogueExamples: [reference]) }
    catch ToolLoopError.repeatedDialogueExample { rejected = true } catch {}
    let attempts = await repeated.requests.count
    return [
        ("dialogue overlap detects strong copy but not fresh answer", DialogueOverlap.stronglyMatches(copied, examples: [reference]) && !DialogueOverlap.stronglyMatches(fresh, examples: [reference])),
        ("short common phrases are not treated as copied examples", !DialogueOverlap.stronglyMatches("Привет!", examples: [CharacterDialogueExample(user: "вопрос", assistant: "Привет, как дела?", technique: "коротко")])),
        ("dialogue retries copied response once without tools", result?.reply == fresh && requests.count == 2 && requests.allSatisfy(\.isEmpty) && calls == 0),
        ("dialogue rejects copy after single regeneration", rejected && attempts == 2),
    ]
}
