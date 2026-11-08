import Foundation
import RebeccAICore

actor RetryModel: OllamaChatting, OllamaStreaming {
    private let client: OllamaClient
    init() throws { client = try OllamaClient() }

    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        let effective = effectiveSettings(settings)
        let started = Date().timeIntervalSince1970 * 1000
        do {
            let answer = try await requestWithRetry(messages: messages, tools: tools, settings: effective,
                                                    started: started, streaming: false)
            record(answer: answer, tools: tools, settings: effective, started: started,
                   firstText: nil, error: nil, messages: messages.count)
            return answer
        } catch {
            record(answer: nil, tools: tools, settings: effective, started: started,
                   firstText: nil, error: error.localizedDescription, messages: messages.count)
            throw error
        }
    }

    func streamChat(messages: [OllamaMessage], settings: ModelSettings,
                    onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        let effective = effectiveSettings(settings)
        let started = Date().timeIntervalSince1970 * 1000
        let clock = FirstTextClock()
        do {
            let answer = try await client.streamChat(messages: messages, settings: effective) { delta in
                if !delta.isEmpty { await clock.mark() }
                await onDelta(delta)
            }
            let first = await clock.value()
            record(answer: answer, tools: [], settings: effective, started: started,
                   firstText: first, error: nil, messages: messages.count)
            return answer
        } catch {
            let first = await clock.value()
            record(answer: nil, tools: [], settings: effective, started: started,
                   firstText: first, error: error.localizedDescription, messages: messages.count)
            throw error
        }
    }

    private func requestWithRetry(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings,
                                  started: Double, streaming: Bool) async throws -> OllamaMessage {
        do {
            return try await client.chat(messages: messages, tools: tools, settings: settings)
        } catch OllamaError.timeout {
            FileHandle.standardError.write(Data("Ollama request timed out; retrying once.\n".utf8))
            do {
                return try await client.chat(messages: messages, tools: tools, settings: settings)
            } catch {
                FileHandle.standardError.write(Data("Ollama retry failed: \(error.localizedDescription)\n".utf8))
                throw error
            }
        }
    }

    private func effectiveSettings(_ settings: ModelSettings) -> ModelSettings {
        let profile = ComparisonProfile.settings()
        let environment = ProcessInfo.processInfo.environment
        var result = settings
        if environment["REBECCAI_MODEL_NAME"] != nil { result.name = profile.name }
        if environment["REBECCAI_CONTEXT_TOKENS"] != nil { result.contextTokens = profile.contextTokens }
        if environment["REBECCAI_NUM_PREDICT_CHAT"] != nil || environment["REBECCAI_NUM_PREDICT"] != nil { result.numPredictChat = profile.numPredictChat }
        if environment["REBECCAI_NUM_PREDICT_ACTION"] != nil || environment["REBECCAI_NUM_PREDICT"] != nil { result.numPredictAction = profile.numPredictAction }
        if environment["REBECCAI_TOP_P"] != nil { result.topP = profile.topP }
        if environment["REBECCAI_TOP_K"] != nil { result.topK = profile.topK }
        if environment["REBECCAI_THINKING"] != nil { result.thinkingMode = profile.thinkingMode }
        if environment["REBECCAI_IDLE_SECONDS"] != nil { result.idleSeconds = profile.idleSeconds }
        if environment["REBECCAI_REQUEST_TIMEOUT_SECONDS"] != nil { result.requestTimeoutSeconds = profile.requestTimeoutSeconds }
        if environment["REBECCAI_TOOL_TIMEOUT_SECONDS"] != nil { result.toolTimeoutSeconds = profile.toolTimeoutSeconds }
        return result
    }

    private func record(answer: OllamaMessage?, tools: [ToolValue], settings: ModelSettings,
                        started: Double, firstText: Double?, error: String?, messages: Int) {
        let finished = Date().timeIntervalSince1970 * 1000
        let names = (answer?.toolCalls ?? []).map(\.function.name)
        ComparisonMetrics.record(model: settings.name, settings: settings, messages: messages, tools: tools.count,
                                 started: started, firstText: firstText, finished: finished,
                                 status: error == nil ? "ok" : "error",
                                 telemetry: answer?.telemetry, toolCalls: names, error: error,
                                 thinkingPresent: !(answer?.thinking ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                 contentEmpty: (answer?.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                 doneReason: answer?.doneReason)
        if let path = ProcessInfo.processInfo.environment["REBECCAI_MODEL_CHECKPOINT"],
           let answer {
            let url = URL(fileURLWithPath: path)
            if !FileManager.default.fileExists(atPath: path) { _ = FileManager.default.createFile(atPath: path, contents: nil) }
            if let handle = try? FileHandle(forWritingTo: url) {
                let data = try? JSONEncoder().encode(["answer": answer.content, "metrics": settings.name])
                if let data { _ = try? handle.seekToEnd(); try? handle.write(contentsOf: data + Data("\n".utf8)); try? handle.synchronize() }
                try? handle.close()
            }
        }
    }
}
