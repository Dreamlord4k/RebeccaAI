import Foundation
import RebeccAICore

/// Record each reply immediately and strip hidden reasoning from the checkpoint.
actor R1CheckpointModel: OllamaStreaming {
    let client: OllamaClient
    let checkpoint: URL
    init(checkpoint: URL) throws { client = try OllamaClient(); self.checkpoint = checkpoint }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        let started = Date()
        let names = tools.compactMap { value -> String? in
            guard case let .object(schema) = value, case let .object(function)? = schema["function"],
                  case let .string(name)? = function["name"] else { return nil }
            return name
        }
        do {
            let reply = try await client.chat(messages: messages, tools: tools, settings: settings)
            try append(["kind": "reply", "elapsed": Date().timeIntervalSince(started), "schemas": names,
                        "answer": reply.content, "tool_calls": reply.toolCalls?.map { call in
                            ["name": call.function.name,
                             "arguments": String(decoding: (try? JSONEncoder().encode(ToolValue.object(call.function.arguments))) ?? Data(), as: UTF8.self)]
                        } ?? [],
                        "temperature": settings.temperature, "num_predict": settings.numPredict,
                        "context": settings.contextTokens, "think": settings.think,
                        "estimated_prompt_tokens": (try? ConversationHistory.estimateRequestTokens(messages: messages, tools: tools)) ?? -1,
                        "actual_prompt_tokens": reply.telemetry?.promptTokens ?? -1,
                        "top_p": settings.topP ?? -1, "top_k": settings.topK ?? -1])
            return reply
        } catch {
            try? append(["kind": "error", "elapsed": Date().timeIntervalSince(started), "error": error.localizedDescription,
                         "schemas": names, "temperature": settings.temperature, "num_predict": settings.numPredict,
                         "context": settings.contextTokens, "think": settings.think,
                         "estimated_prompt_tokens": (try? ConversationHistory.estimateRequestTokens(messages: messages, tools: tools)) ?? -1])
            throw error
        }
    }
    func streamChat(messages: [OllamaMessage], settings: ModelSettings,
                    onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        let started = Date()
        do {
            let reply = try await client.streamChat(messages: messages, settings: settings, onDelta: onDelta)
            try append(["kind": "reply", "elapsed": Date().timeIntervalSince(started), "schemas": [],
                        "answer": reply.content, "tool_calls": [], "temperature": settings.temperature,
                        "num_predict": settings.numPredict, "context": settings.contextTokens, "think": settings.think,
                        "estimated_prompt_tokens": (try? ConversationHistory.estimateRequestTokens(messages: messages, tools: [])) ?? -1,
                        "actual_prompt_tokens": reply.telemetry?.promptTokens ?? -1,
                        "top_p": settings.topP ?? -1, "top_k": settings.topK ?? -1])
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
