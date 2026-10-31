import Foundation
import RebeccAICore

private actor RecoveryModel: OllamaChatting {
    var count = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        if count > 1 { throw URLError(.timedOut) }
        let call = OllamaToolCall(function: .init(name: "write_text", arguments: ["path": .string("/tmp/note.md"), "text": .string("hello")]))
        return OllamaMessage(role: "assistant", content: "", toolCalls: [call])
    }
}
private actor RecoveryRunner: ToolInvoking {
    var calls = 0
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        calls += 1
        return .object(["path": .string("/tmp/note.md"), "verified": .boolean(true)])
    }
}
func recoveryChecks() async -> [(String, Bool)] {
    let model = RecoveryModel(), runner = RecoveryRunner()
    var reported = false
    do {
        _ = try await ToolLoop(model: model, runner: runner).run(text: "Запиши текст в файл", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    } catch let error as PartialExecutionError {
        reported = error.completed.contains { $0.contains("/tmp/note.md") }
    } catch {}
    let calls = await runner.calls
    return [("timeout after write reports completed target without repeating", reported && calls == 1)]
}
