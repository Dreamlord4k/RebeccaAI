import Foundation
import RebeccAICore

actor Capture {
    var chunks: [String] = []
    func add(_ value: String) { chunks.append(value) }
    func value() -> String { chunks.joined() }
}

actor MetricsCapture {
    var estimate: Int?
    var telemetry: OllamaTelemetry?
    var progress = 0
    func setEstimate(_ value: Int) { estimate = value }
    func setTelemetry(_ value: OllamaTelemetry) { telemetry = value }
    func addProgress() { progress += 1 }
    func values() -> (Int?, OllamaTelemetry?) { (estimate, telemetry) }
    func progressCount() -> Int { progress }
}

struct StaticTransport: OllamaTransport {
    let body: String
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse {
        OllamaHTTPResponse(status: 200, data: Data(body.utf8))
    }
}

actor StreamTransport: OllamaStreamingTransport {
    let lines: [String]
    let status: Int
    private(set) var body: Data?
    init(_ lines: [String], status: Int = 200) { self.lines = lines; self.status = status }
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse { throw OllamaError.invalidResponse }
    func stream(_ request: URLRequest, onLine: @escaping @Sendable (Data) async throws -> Void) async throws -> Int {
        body = request.httpBody
        if status == 200 { for line in lines { try Task.checkCancellation(); try await onLine(Data(line.utf8)) } }
        return status
    }
    func sentStreamFlag() -> Bool {
        guard let body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return false }
        return json["stream"] as? Bool == true && (json["tools"] as? [Any])?.isEmpty == true
    }
}

struct InterruptedTransport: OllamaStreamingTransport {
    let timeout: Bool
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse { throw OllamaError.invalidResponse }
    func stream(_ request: URLRequest, onLine: @escaping @Sendable (Data) async throws -> Void) async throws -> Int {
        if timeout { throw URLError(.timedOut) }
        try await Task.sleep(for: .seconds(30))
        return 200
    }
}

actor FakeModel: OllamaStreaming {
    private(set) var chatCount = 0
    private(set) var streamCount = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        chatCount += 1
        return OllamaMessage(role: "assistant", content: "Совершенно самостоятельный ответ собеседнику.", telemetry: OllamaTelemetry(promptTokens: 10, generatedTokens: 5, generationNanoseconds: 1_000_000_000))
    }
    func streamChat(messages: [OllamaMessage], settings: ModelSettings, onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        streamCount += 1
        await onDelta("Живой ответ")
        return OllamaMessage(role: "assistant", content: "Живой ответ",
                             telemetry: OllamaTelemetry(promptTokens: 10, generatedTokens: 5, generationNanoseconds: 1_000_000_000))
    }
    func counts() -> (Int, Int) { (chatCount, streamCount) }
}
struct NoTools: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        fatalError("Tool invocation in conversation")
    }
}

@main struct Checks {
    static func main() async throws {
        let first = #"{"message":{"role":"assistant","content":"Привет"},"done":false}"#
        let last = #"{"message":{"role":"assistant","content":" мир"},"done":true,"prompt_eval_count":12,"eval_count":20,"eval_duration":1000000000}"#
        let truncatedLast = #"{"message":{"role":"assistant","content":" обрезано"},"done":true,"done_reason":"length"}"#
        let transport = StreamTransport([first, last])
        let client = try OllamaClient(transport: transport)
        let capture = Capture()
        let result = try await client.streamChat(messages: [], settings: ModelSettings()) { await capture.add($0) }
        let output = await capture.value()
        let flag = await transport.sentStreamFlag()
        precondition(result.content == "Привет мир" && output == result.content && flag)
        precondition(result.telemetry?.promptTokens == 12 && result.telemetry?.tokensPerSecond == 20)
        let truncatedResult = try await OllamaClient(transport: StreamTransport([first, truncatedLast])).streamChat(messages: [], settings: ModelSettings()) { _ in }
        precondition(truncatedResult.truncated)
        let encoded = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        precondition(!encoded.contains("telemetry") && !encoded.contains("eval_count"), "telemetry leaked into model context")

        let unfinished = try OllamaClient(transport: StreamTransport([first]))
        do { _ = try await unfinished.streamChat(messages: [], settings: ModelSettings()) { _ in }; preconditionFailure("unfinished stream accepted") }
        catch OllamaError.invalidResponse {}
        for lines in [["not json"], [#"{"message":{"role":"assistant","tool_calls":[{"function":{"name":"run_shell","arguments":{}}}]},"done":true}"#]] {
            let bad = try OllamaClient(transport: StreamTransport(lines))
            do { _ = try await bad.streamChat(messages: [], settings: ModelSettings()) { _ in }; preconditionFailure("invalid stream accepted") }
            catch OllamaError.invalidStreamLine(let line) { precondition(line == 1) }
        }
        let badSecond = try OllamaClient(transport: StreamTransport([first, "not json"]))
        do { _ = try await badSecond.streamChat(messages: [], settings: ModelSettings()) { _ in }; preconditionFailure("bad second line accepted") }
        catch OllamaError.invalidStreamLine(let line) { precondition(line == 2) }
        let missing = try OllamaClient(transport: StreamTransport([], status: 404))
        do { _ = try await missing.streamChat(messages: [], settings: ModelSettings()) { _ in }; preconditionFailure("404 accepted") }
        catch OllamaError.modelNotFound {}
        let staticClient = try OllamaClient(transport: StaticTransport(body: #"{"done":true,"message":{"role":"assistant","content":"ответ"},"prompt_eval_count":15,"eval_count":6,"eval_duration":2000000000}"#))
        let bufferedReply = try await staticClient.chat(messages: [])
        precondition(bufferedReply.telemetry?.promptTokens == 15 && bufferedReply.telemetry?.tokensPerSecond == 3)
        let runtimeClient = try OllamaClient(transport: StaticTransport(body: #"{"models":[{"name":"example:latest","context_length":4096}]}"#))
        let runtime = try await runtimeClient.runningModel("example")
        precondition(runtime?.contextTokens == 4096)
        let timed = try OllamaClient(transport: InterruptedTransport(timeout: true))
        do { _ = try await timed.streamChat(messages: [], settings: ModelSettings()) { _ in }; preconditionFailure("timeout accepted") }
        catch OllamaError.timeout {}
        let cancellable = try OllamaClient(transport: InterruptedTransport(timeout: false))
        let pending = Task { try await cancellable.streamChat(messages: [], settings: ModelSettings()) { _ in } }
        pending.cancel()
        do { _ = try await pending.value; preconditionFailure("cancellation accepted") }
        catch is CancellationError {}

        let model = FakeModel()
        let loop = ToolLoop(model: model, runner: NoTools(), registry: ToolRegistry([]))
        let example = CharacterDialogueExample(user: "тест", assistant: "Этот образец нельзя повторять дословно")
        let buffered = Capture()
        let metrics = MetricsCapture()
        var genericSettings = ModelSettings()
        genericSettings.name = "qwen3:8b"
        _ = try await loop.run(text: "Привет", history: ConversationHistory(), settings: genericSettings,
                               context: ToolContext(), intent: .conversation, dialogueExamples: [example],
                               onDelta: { await buffered.add($0) }, onEstimate: { await metrics.setEstimate($0) },
                               onTelemetry: { await metrics.setTelemetry($0) }, onProgress: { await metrics.addProgress() })
        let firstCounts = await model.counts()
        let bufferedOutput = await buffered.value()
        precondition(firstCounts.0 == 0 && firstCounts.1 == 1 && bufferedOutput.isEmpty, "post-filter must buffer")
        let metricValues = await metrics.values()
        let progressCount = await metrics.progressCount()
        precondition((metricValues.0 ?? 0) > 0 && metricValues.1?.promptTokens == 10 && progressCount > 0)
        let streamed = Capture()
        _ = try await loop.run(text: "Привет", history: ConversationHistory(), settings: genericSettings,
                               context: ToolContext(), intent: .conversation, dialogueExamples: [example],
                               personaEnabled: false, onDelta: { await streamed.add($0) })
        let secondCounts = await model.counts()
        let streamedOutput = await streamed.value()
        precondition(secondCounts.1 == 2 && streamedOutput == "Живой ответ")
        var history = ConversationHistory()
        for _ in 0..<12 {
            try history.append([OllamaMessage(role: "user", content: String(repeating: "a", count: 1000)),
                                OllamaMessage(role: "assistant", content: String(repeating: "b", count: 1000))])
        }
        let trimmed = try history.requestMessages(system: "system", current: [OllamaMessage(role: "user", content: "now")], tools: [], contextTokens: 2048)
        let estimate = try ConversationHistory.estimateRequestTokens(messages: trimmed, tools: [])
        precondition(estimate <= 1536 && trimmed.count < history.turns.count * 2 + 2, "estimate must use trimmed request")
        print("PASS: streamed response, protocol errors and post-filter buffering")
    }
}
