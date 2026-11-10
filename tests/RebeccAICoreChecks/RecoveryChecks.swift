import Foundation
import RebeccAICore

private actor RecoveryModel: OllamaChatting {
    var count = 0
    let path: String
    init(path: String) { self.path = path }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        if count > 1 { throw URLError(.timedOut) }
        let call = OllamaToolCall(function: .init(name: "write_text", arguments: ["path": .string(path), "text": .string("hello")]))
        return OllamaMessage(role: "assistant", content: "", toolCalls: [call])
    }
}
private actor RecoveryRunner: ToolInvoking {
    var calls = 0
    let file: URL
    init(file: URL) { self.file = file }
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        calls += 1
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        return .object(["path": .string(file.path), "verified": .boolean(true)])
    }
}
func recoveryChecks() async -> [(String, Bool)] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/recovery-\(UUID().uuidString)")
    do { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) } catch { return [("recovery fixture", false)] }
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("note.md")
    let model = RecoveryModel(path: file.path), runner = RecoveryRunner(file: file)
    var reported = false
    do {
        _ = try await ToolLoop(model: model, runner: runner).run(text: "Запиши текст в файл \(file.path)", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    } catch let error as PartialExecutionError {
        reported = error.completed.contains { $0.contains(file.path) }
    } catch {}
    let calls = await runner.calls
    let contents = try? String(contentsOf: file, encoding: .utf8)
    return [("timeout after write reports completed target without repeating", reported && calls == 1 && contents == "hello")]
}
