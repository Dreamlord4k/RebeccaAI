import Foundation
import RebeccAICore

private actor CorpusStaleModel: OllamaChatting {
    let path: String, version: String
    var messages: [[OllamaMessage]] = []
    init(path: String, version: String) { self.path = path; self.version = version }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        self.messages.append(messages)
        if self.messages.count == 1 {
            let args: [String: ToolValue] = ["path": .string(path), "version": .string(version), "search": .string("старое"), "text": .string("новое")]
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "write_text", arguments: args))])
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}
private actor CorpusStaleAudit: ToolAudit {
    var names: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { names.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct CorpusStaleDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
func staleCorpusChecks() async -> [(String, Bool)] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/corpus-stale-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    do {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("note.md")
        try "старое".write(to: file, atomically: true, encoding: .utf8)
        let audit = CorpusStaleAudit(), runner = ToolRunner(registry: .builtins, approver: CorpusStaleDeny(), audit: audit)
        let read = try await runner.invoke(name: "read_text", arguments: ["path": .string(file.path)], source: .llm)
        guard case let .object(fields) = read, case let .string(version)? = fields["version"] else { return [("corpus 22 read fixture", false)] }
        let content = String(decoding: try JSONEncoder().encode(read), as: UTF8.self)
        let previousCall = OllamaToolCall(function: .init(name: "read_text", arguments: ["path": .string(file.path)]))
        var history = ConversationHistory()
        try history.append([OllamaMessage(role: "user", content: "Прочитай файл"), OllamaMessage(role: "assistant", content: "", toolCalls: [previousCall]), OllamaMessage(role: "tool", content: content, toolName: "read_text"), OllamaMessage(role: "assistant", content: "Прочитано.")])
        try "внешнее изменение".write(to: file, atomically: true, encoding: .utf8)
        let model = CorpusStaleModel(path: file.path, version: version)
        let result = try await ToolLoop(model: model, runner: runner).run(text: "Исправь слово в файле \(file.path)", history: history, settings: ModelSettings(), context: ToolContext())
        let preserved = try String(contentsOf: file, encoding: .utf8) == "внешнее изменение"
        let messages = await model.messages, calls = await audit.names
        return [("corpus 22 stale version preserves external edit", preserved && result.reply.contains("Не удалось") && calls == ["read_text", "write_text"] && messages.first?.contains(where: { $0.content.contains(version) }) == true)]
    } catch { return [("corpus 22 fixture: \(error)", false)] }
}
