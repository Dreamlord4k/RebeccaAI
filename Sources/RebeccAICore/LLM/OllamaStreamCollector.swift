import Foundation

actor OllamaStreamCollector {
    private struct Chunk: Decodable {
        struct Message: Decodable {
            let role: String?
            let content: String?
            let thinking: String?
            let tool_calls: [OllamaToolCall]?
        }
        let message: Message?
        let done: Bool
        let done_reason: String?
        let prompt_eval_count: Int?
        let eval_count: Int?
        let eval_duration: Int64?
    }

    private let onDelta: @Sendable (String) async -> Void
    private var content = ""
    private var thinking = ""
    private var doneReason: String?
    private var finished = false
    private var telemetry: OllamaTelemetry?
    private var truncated = false
    private var lineNumber = 0

    init(onDelta: @escaping @Sendable (String) async -> Void) { self.onDelta = onDelta }

    func accept(_ line: Data) async throws {
        lineNumber += 1
        guard !finished else { throw OllamaError.invalidStreamLine(lineNumber) }
        let chunk: Chunk
        do { chunk = try JSONDecoder().decode(Chunk.self, from: line) }
        catch { throw OllamaError.invalidStreamLine(lineNumber) }
        guard let message = chunk.message, message.role == nil || message.role == "assistant",
              message.tool_calls?.isEmpty != false else { throw OllamaError.invalidStreamLine(lineNumber) }
        let delta = message.content ?? ""
        content += delta
        thinking += message.thinking ?? ""
        if !delta.isEmpty { await onDelta(delta) }
        finished = chunk.done
        if chunk.done { doneReason = chunk.done_reason }
        if chunk.done && chunk.done_reason == "length" { truncated = true }
        if chunk.done && (chunk.prompt_eval_count != nil || chunk.eval_count != nil || chunk.eval_duration != nil) {
            telemetry = OllamaTelemetry(promptTokens: chunk.prompt_eval_count, generatedTokens: chunk.eval_count,
                                        generationNanoseconds: chunk.eval_duration)
        }
    }

    func result() throws -> OllamaMessage {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let thoughts = thinking.trimmingCharacters(in: .whitespacesAndNewlines)
        guard finished, !text.isEmpty || !thoughts.isEmpty else { throw OllamaError.invalidResponse }
        return OllamaMessage(role: "assistant", content: content, telemetry: telemetry, truncated: truncated,
                             thinking: thoughts.isEmpty ? nil : thinking, doneReason: doneReason)
    }
}
