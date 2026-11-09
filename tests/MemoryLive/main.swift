import Foundation
import RebeccAICore

actor LiveCapture: OllamaStreaming {
    private let client: OllamaClient
    var sent: [OllamaMessage] = []
    init() throws { client = try OllamaClient() }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        sent = messages
        return try await client.chat(messages: messages, tools: tools, settings: settings)
    }
    func streamChat(messages: [OllamaMessage], settings: ModelSettings, onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        sent = messages
        return try await client.streamChat(messages: messages, settings: settings, onDelta: onDelta)
    }
}
actor Deny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
actor Audit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

@main struct MemoryLive {
    static func checkpoint(_ value: [String: String], file: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) + Data("\n".utf8)
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd(); try handle.write(contentsOf: data); try handle.synchronize()
    }
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("memory.json"), log = root.appendingPathComponent("results.jsonl")
        let store = MemoryStore(file: file), service = MemoryService(store: store)
        let registry = ToolRegistry([RegisteredTool(MemorySaveTool.self), RegisteredTool(MemoryForgetTool.self)])
        let runner = ToolRunner(registry: registry, approver: Deny(), audit: MemoryAudit(downstream: Audit()))
        let bridge = MemoryChatBridge(runner: runner, memory: service)
        let saved = try await bridge.respond(text: "Запомни моя любимая ягода — малина", hasAttachments: false)
        guard saved?.reply == "Запомнила." else { fatalError("save failed") }
        let reopened = try await MemoryStore(file: file).load()
        guard reopened.records.contains(where: { $0.text.contains("малина") }) else { fatalError("not persisted") }
        try checkpoint(["stage":"save", "status":"pass", "actual_storage":"малина"], file: log)
        let question = "Какая моя любимая ягода? Ответь коротко."
        let capture = try LiveCapture()
        let model = MemoryAwareModel(underlying: capture, memory: service, currentText: question)
        var settings = ModelSettings(); settings.name = "qwen3.5:9b-q4_K_M"; settings.contextTokens = 4096; settings.numPredict = 128; settings.think = false
        let messages = [OllamaMessage(role: "system", content: "Отвечай по-русски по данным запроса. Если не знаешь, скажи об этом."), OllamaMessage(role: "user", content: question)]
        let result = try await model.chat(messages: messages, tools: [], settings: settings)
        let actual = await capture.sent
        let contains = actual.first?.content.contains("малина") == true
        let answered = result.content.lowercased().contains("малин")
        try checkpoint(["stage":"live-use", "prompt_contains_memory":String(contains), "answer":result.content, "status":contains && answered ? "pass" : "fail"], file: log)
        guard contains && answered else { fatalError("live memory use failed") }
        _ = try await bridge.respond(text: "Забудь малина", hasAttachments: false)
        let forgotten = try await MemoryStore(file: file).load()
        guard forgotten.records.isEmpty else { fatalError("forget failed") }
        let after = try await model.chat(messages: messages, tools: [], settings: settings)
        let afterPrompt = await capture.sent
        let removed = afterPrompt.first?.content.contains("малина") == false
        try checkpoint(["stage":"live-forget", "prompt_excludes_memory":String(removed), "answer":after.content, "status":removed ? "pass" : "fail"], file: log)
        guard removed else { fatalError("forgotten memory in prompt") }
        print("PASS: actual Ollama requests and storage confirm save, use and forget")
    }
}
