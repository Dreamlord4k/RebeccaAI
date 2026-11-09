import Foundation
import RebeccAICore

/// Record each reply immediately and strip hidden reasoning from the checkpoint.
actor R1CheckpointModel: OllamaChatting {
    let client: OllamaClient
    let checkpoint: URL
    init(checkpoint: URL) throws { client = try OllamaClient(); self.checkpoint = checkpoint }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        let started = Date()
        do {
            let reply = try await client.chat(messages: messages, tools: tools, settings: settings)
            let names = tools.compactMap { value -> String? in
                guard case let .object(schema) = value, case let .object(function)? = schema["function"],
                      case let .string(name)? = function["name"] else { return nil }
                return name
            }
            try append(["kind": "reply", "elapsed": Date().timeIntervalSince(started), "schemas": names,
                        "answer": reply.content, "tool_calls": reply.toolCalls?.map { $0.function.name } ?? [],
                        "temperature": settings.temperature, "num_predict": settings.numPredict,
                        "context": settings.contextTokens, "think": settings.think])
            return reply
        } catch {
            try? append(["kind": "error", "elapsed": Date().timeIntervalSince(started), "error": error.localizedDescription])
            throw error
        }
    }
    private func append(_ object: [String: Any]) throws {
        let bytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        if !FileManager.default.fileExists(atPath: checkpoint.path) { FileManager.default.createFile(atPath: checkpoint.path, contents: nil) }
        let file = try FileHandle(forWritingTo: checkpoint); defer { try? file.close() }
        try file.seekToEnd(); try file.write(contentsOf: bytes + Data("\n".utf8)); try file.synchronize()
    }
}
