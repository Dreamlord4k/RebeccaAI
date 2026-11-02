import Foundation

actor OllamaStreamCollector {
    private struct Chunk: Decodable {
        struct Message: Decodable {
            let role: String?
            let content: String?
            let tool_calls: [OllamaToolCall]?
        }
        let message: Message?
        let done: Bool
        let prompt_eval_count: Int?
        let eval_count: Int?
        let eval_duration: Int64?
    }

    private let onDelta: @Sendable (String) async -> Void
    private var content = ""
    private var finished = false
    private var telemetry: OllamaTelemetry?

    init(onDelta: @escaping @Sendable (String) async -> Void) { self.onDelta = onDelta }

    func accept(_ line: Data) async throws {
        guard !finished, let chunk = try? JSONDecoder().decode(Chunk.self, from: line),
              let message = chunk.message, message.role == nil || message.role == "assistant",
              message.tool_calls?.isEmpty != false else { throw OllamaError.invalidResponse }
        let delta = message.content ?? ""
        content += delta
        if !delta.isEmpty { await onDelta(delta) }
        finished = chunk.done
        if chunk.done && (chunk.prompt_eval_count != nil || chunk.eval_count != nil || chunk.eval_duration != nil) {
            telemetry = OllamaTelemetry(promptTokens: chunk.prompt_eval_count, generatedTokens: chunk.eval_count,
                                        generationNanoseconds: chunk.eval_duration)
        }
    }

    func result() throws -> OllamaMessage {
        guard finished, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw OllamaError.invalidResponse }
        return OllamaMessage(role: "assistant", content: content, telemetry: telemetry)
    }
}
