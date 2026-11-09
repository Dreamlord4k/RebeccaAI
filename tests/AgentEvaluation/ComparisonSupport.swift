import Foundation
import RebeccAICore

/// Test-only profile shared by every live comparison probe. Production settings
/// are not changed; the profile is read from the environment so Qwen and Gemma
/// can run on the same corpus with the same budget.
enum ComparisonProfile {
    static func settings() -> ModelSettings {
        let environment = ProcessInfo.processInfo.environment
        var settings = ModelSettings()
        settings.name = environment["REBECCAI_MODEL_NAME"] ?? settings.name
        settings.contextTokens = Int(environment["REBECCAI_CONTEXT_TOKENS"] ?? "") ?? 8192
        settings.numPredictChat = Int(environment["REBECCAI_NUM_PREDICT_CHAT"] ?? environment["REBECCAI_NUM_PREDICT"] ?? "") ?? 512
        settings.numPredictAction = Int(environment["REBECCAI_NUM_PREDICT_ACTION"] ?? environment["REBECCAI_NUM_PREDICT"] ?? "") ?? 2048
        settings.numPredict = settings.numPredictChat
        settings.temperature = Double(environment["REBECCAI_TEMPERATURE"] ?? "") ?? settings.temperature
        settings.chatTemperature = Double(environment["REBECCAI_CHAT_TEMPERATURE"] ?? "") ?? 0.7
        settings.actionTemperature = Double(environment["REBECCAI_ACTION_TEMPERATURE"] ?? "") ?? 0.1
        settings.idleSeconds = Int(environment["REBECCAI_IDLE_SECONDS"] ?? "") ?? 300
        settings.requestTimeoutSeconds = Int(environment["REBECCAI_REQUEST_TIMEOUT_SECONDS"] ?? "") ?? 120
        settings.toolTimeoutSeconds = Int(environment["REBECCAI_TOOL_TIMEOUT_SECONDS"] ?? "") ?? 120
        if let value = Double(environment["REBECCAI_TOP_P"] ?? "") { settings.topP = value }
        settings.topK = Int(environment["REBECCAI_TOP_K"] ?? "") ?? settings.topK
        settings.thinkingMode = ThinkingMode(rawValue: environment["REBECCAI_THINKING"] ?? "") ?? .auto
        // Live comparison probes are explicit test profiles. Production resolves
        // capabilities through /api/show; probes opt in to a known profile so a
        // missing resolver does not silently disable thinking.
        let capabilityList = environment["REBECCAI_MODEL_CAPABILITIES"]
            ?? "completion,vision,tools,thinking"
        let capabilities = Set(capabilityList.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        })
        settings.capabilities = ModelCapabilities(
            model: settings.name, isKnown: true,
            thinking: capabilities.contains("thinking"),
            vision: capabilities.contains("vision"),
            audio: capabilities.contains("audio"),
            tools: capabilities.contains("tools"),
            contextTokens: Int(environment["REBECCAI_MODEL_CONTEXT_TOKENS"] ?? ""),
            version: environment["REBECCAI_MODEL_VERSION"] ?? "comparison-profile"
        )
        return settings
    }
}

enum ComparisonMetrics {
    static func append(_ fields: [String: Any]) {
        guard let path = path else { return }
        do {
            let url = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: path) {
                _ = FileManager.default.createFile(atPath: path, contents: nil)
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            let data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
            try handle.seekToEnd()
            try handle.write(contentsOf: data + Data("\n".utf8))
            try handle.synchronize()
        } catch {
            FileHandle.standardError.write(Data("metrics checkpoint failed: \(error.localizedDescription)\n".utf8))
        }
    }

    static func record(model: String, settings: ModelSettings, messages: Int, tools: Int,
                       started: Double, firstText: Double?, finished: Double, status: String,
                       telemetry: OllamaTelemetry?, toolCalls: [String], error: String? = nil,
                       thinkingPresent: Bool = false, contentEmpty: Bool = false, doneReason: String? = nil) {
        var fields: [String: Any] = [
            "model": model,
            "messages": messages,
            "tools": tools,
            "started_ms": started,
            "finished_ms": finished,
            "total_ms": max(0, finished - started),
            "streaming": firstText != nil,
            "status": status,
            "tool_calls": toolCalls,
            "context_tokens": settings.contextTokens,
            "num_predict": settings.numPredict,
            "num_predict_chat": settings.numPredictChat,
            "num_predict_action": settings.numPredictAction,
            "think": settings.think,
            "thinking_mode": settings.thinkingMode.rawValue,
            "temperature": settings.temperature,
            "keep_alive_seconds": settings.idleSeconds,
            "request_timeout_seconds": settings.requestTimeoutSeconds,
            "thinking_present": thinkingPresent,
            "content_empty": contentEmpty,
        ]
        if let doneReason { fields["done_reason"] = doneReason }
        if let firstText {
            fields["ttft_ms"] = max(0, firstText - started)
        } else {
            fields["ttft_ms"] = max(0, finished - started)
        }
        if let telemetry {
            fields["prompt_tokens"] = telemetry.promptTokens as Any
            fields["generated_tokens"] = telemetry.generatedTokens as Any
            fields["tokens_per_second"] = telemetry.tokensPerSecond as Any
        }
        if let topP = settings.topP { fields["top_p"] = topP }
        if let topK = settings.topK { fields["top_k"] = topK }
        if let error { fields["error"] = error }
        append(fields)
    }

    private static var path: String? {
        let environment = ProcessInfo.processInfo.environment
        if let explicit = environment["REBECCAI_MODEL_METRICS"], !explicit.isEmpty { return explicit }
        if let checkpoint = environment["REBECCAI_MODEL_CHECKPOINT"], !checkpoint.isEmpty {
            return checkpoint + ".metrics.jsonl"
        }
        return nil
    }
}

actor FirstTextClock {
    private var first: Double?
    func mark() {
        if first == nil { first = Date().timeIntervalSince1970 * 1000 }
    }
    func value() -> Double? { first }
}
