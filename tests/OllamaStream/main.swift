import Foundation
import RebeccAICore

actor Capture {
    var chunks: [String] = []
    func add(_ value: String) { chunks.append(value) }
    func value() -> String { chunks.joined() }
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
        return OllamaMessage(role: "assistant", content: "Совершенно самостоятельный ответ собеседнику.")
    }
    func streamChat(messages: [OllamaMessage], settings: ModelSettings, onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        streamCount += 1
        await onDelta("Живой ответ")
        return OllamaMessage(role: "assistant", content: "Живой ответ")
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
        let last = #"{"message":{"role":"assistant","content":" мир"},"done":true}"#
        let transport = StreamTransport([first, last])
        let client = try OllamaClient(transport: transport)
        let capture = Capture()
        let result = try await client.streamChat(messages: [], settings: ModelSettings()) { await capture.add($0) }
        let output = await capture.value()
        let flag = await transport.sentStreamFlag()
        precondition(result.content == "Привет мир" && output == result.content && flag)

        for lines in [[first], ["not json"], [#"{"message":{"role":"assistant","tool_calls":[{"function":{"name":"run_shell","arguments":{}}}]},"done":true}"#]] {
            let bad = try OllamaClient(transport: StreamTransport(lines))
            do { _ = try await bad.streamChat(messages: [], settings: ModelSettings()) { _ in }; preconditionFailure("invalid stream accepted") }
            catch OllamaError.invalidResponse {}
        }
        let missing = try OllamaClient(transport: StreamTransport([], status: 404))
        do { _ = try await missing.streamChat(messages: [], settings: ModelSettings()) { _ in }; preconditionFailure("404 accepted") }
        catch OllamaError.modelNotFound {}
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
        _ = try await loop.run(text: "Привет", history: ConversationHistory(), settings: ModelSettings(),
                               context: ToolContext(), intent: .conversation, dialogueExamples: [example],
                               onDelta: { await buffered.add($0) })
        let firstCounts = await model.counts()
        let bufferedOutput = await buffered.value()
        precondition(firstCounts.0 == 1 && firstCounts.1 == 0 && bufferedOutput.isEmpty, "post-filter must buffer")
        let streamed = Capture()
        _ = try await loop.run(text: "Привет", history: ConversationHistory(), settings: ModelSettings(),
                               context: ToolContext(), intent: .conversation, dialogueExamples: [example],
                               personaEnabled: false, onDelta: { await streamed.add($0) })
        let secondCounts = await model.counts()
        let streamedOutput = await streamed.value()
        precondition(secondCounts.1 == 1 && streamedOutput == "Живой ответ")
        print("PASS: streamed response, protocol errors and post-filter buffering")
    }
}
