import Foundation
@testable import RebeccAICore

private actor MockOllama: OllamaTransport {
    private(set) var requests: [URLRequest] = []
    let status: Int
    let body: Data
    let delay: UInt64
    init(status: Int = 200, body: String, delay: UInt64 = 0) {
        self.status = status; self.body = Data(body.utf8); self.delay = delay
    }
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse {
        requests.append(request)
        if delay > 0 { try await Task.sleep(nanoseconds: delay) }
        return OllamaHTTPResponse(status: status, data: body)
    }
}
private struct TimeoutOllama: OllamaTransport {
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse { throw URLError(.timedOut) }
}
private struct UnavailableOllama: OllamaTransport {
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse { throw URLError(.cannotConnectToHost) }
}
private final class StalledOllamaProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.path == "/stall" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}

func ollamaClientChecks() async -> [(String, Bool)] {
    let badURLs = ["https://example.com:11434", "http://example.com:11434", "http://127.0.0.1:80", "http://user@localhost:11434", "http://localhost:11434/other"]
    let endpoints = badURLs.allSatisfy { value in URL(string: value).map { (try? OllamaClient(baseURL: $0)) == nil } ?? true }
    let mock = MockOllama(body: "{\"done\":true,\"message\":{\"role\":\"assistant\",\"content\":\"Привет\",\"thinking\":\"private\"}}")
    let client = try? OllamaClient(baseURL: URL(string: "http://localhost:11434")!, transport: mock)
    let result = try? await client?.chat(messages: [OllamaMessage(role: "user", content: "Привет")])
    let request = await mock.requests.first
    var customSettings = ModelSettings(); customSettings.requestTimeoutSeconds = 47; customSettings.numPredict = 1024
    customSettings.think = true; customSettings.topP = 0.9; customSettings.topK = 50
    _ = try? await client?.chat(messages: [OllamaMessage(role: "user", content: "Тест")], settings: customSettings)
    let customRequest = await mock.requests.last
    let body = request?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let options = body?["options"] as? [String: Any]
    let customBody = customRequest?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let customOptions = customBody?["options"] as? [String: Any]
    let payload = request?.url?.absoluteString == "http://127.0.0.1:11434/api/chat" && body?["model"] as? String == "qwen3.5:9b-q4_K_M"
        && body?["think"] as? Bool == false && body?["stream"] as? Bool == false
        && body?["keep_alive"] as? String == "300s" && options?["num_ctx"] as? Int == 8192
    let imageMessage = OllamaMessage(role: "user", content: "Смотри", images: [Data([1, 2, 3])], hasAttachments: true)
    _ = try? await client?.chat(messages: [imageMessage])
    let imageRequest = await mock.requests.last
    let imageBody = imageRequest?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let imageMessages = imageBody?["messages"] as? [[String: Any]]
    let imagePayload = imageMessages?.first?["images"] as? [String]
    let callsMock = MockOllama(body: "{\"done\":true,\"message\":{\"role\":\"assistant\",\"tool_calls\":[{\"id\":\"call-1\",\"function\":{\"name\":\"system_stats\",\"arguments\":{}}}]}}")
    let callsClient = try? OllamaClient(transport: callsMock)
    let call = try? await callsClient?.chat(messages: [])
    let stringCallsMock = MockOllama(body: "{\"done\":true,\"message\":{\"role\":\"assistant\",\"tool_calls\":[{\"id\":\"call-2\",\"function\":{\"name\":\"read_text\",\"arguments\":\"{\\\"path\\\":\\\"/tmp/x\\\"}\"}}]}}")
    let stringCallsClient = try? OllamaClient(transport: stringCallsMock)
    let stringCall = try? await stringCallsClient?.chat(messages: [])
    let broken = try? OllamaClient(transport: MockOllama(body: "not-json"))
    var invalid = false
    do { _ = try await broken?.chat(messages: []) } catch OllamaError.invalidResponse { invalid = true } catch {}
    let missing = try? OllamaClient(transport: MockOllama(status: 404, body: "{}"))
    var notFound = false
    do { _ = try await missing?.chat(messages: []) } catch OllamaError.modelNotFound { notFound = true } catch {}
    let slow = try? OllamaClient(transport: MockOllama(body: "{}", delay: 1_000_000_000))
    let task = Task { try await slow?.chat(messages: []) }
    task.cancel()
    var cancelled = false
    do { _ = try await task.value } catch is CancellationError { cancelled = true } catch {}
    let local = LocalOllamaTransport()
    var blockedDirect = false
    do { _ = try await local.send(URLRequest(url: URL(string: "https://example.com")!)) }
    catch OllamaError.invalidEndpoint { blockedDirect = true } catch {}
    let huge = try? OllamaClient(transport: MockOllama(body: String(repeating: "a", count: 2 * 1024 * 1024 + 1)))
    var oversized = false
    do { _ = try await huge?.chat(messages: []) } catch OllamaError.responseTooLarge { oversized = true } catch {}
    let truncatedClient = try? OllamaClient(transport: MockOllama(body: "{\"done\":true,\"done_reason\":\"length\",\"message\":{\"role\":\"assistant\",\"content\":\"обрезано\"}}"))
    let truncatedReply = try? await truncatedClient?.chat(messages: [])
    let tags = try? OllamaClient(transport: MockOllama(body: "{\"models\":[]}"))
    let ready: Bool
    do { try await tags?.readiness(); ready = tags != nil } catch { ready = false }
    let timeoutClient = try? OllamaClient(transport: TimeoutOllama())
    var timeout = false
    do { _ = try await timeoutClient?.chat(messages: []) } catch OllamaError.timeout { timeout = true } catch {}
    let unavailableClient = try? OllamaClient(transport: UnavailableOllama())
    var unavailable = false
    do { _ = try await unavailableClient?.chat(messages: []) } catch OllamaError.unavailable { unavailable = true } catch {}
    let loadedClient = try? OllamaClient(transport: MockOllama(body: "{\"models\":[{\"name\":\"qwen3:8b\"}]}"))
    let loaded = (try? await loadedClient?.isModelLoaded("qwen3:8b")) == true
    var stalled = URLRequest(url: URL(string: "http://127.0.0.1:11434/stall")!, timeoutInterval: 0.25)
    stalled.httpMethod = "GET"
    let start = Date()
    var boundedWait = false
    do { _ = try await LocalOllamaTransport(protocolClasses: [StalledOllamaProtocol.self]).send(stalled) }
    catch let error as URLError where error.code == .timedOut { boundedWait = Date().timeIntervalSince(start) < 5 }
    catch {}
    let thinkingMock = MockOllama(body: "{\"done\":true,\"done_reason\":\"length\",\"message\":{\"role\":\"assistant\",\"content\":\"\",\"thinking\":\"размышление\"}}")
    let thinkingClient = try? OllamaClient(transport: thinkingMock)
    let thinkingReply = try? await thinkingClient?.chat(messages: [])
    let outboundMessage = OllamaMessage(role: "assistant", content: "ответ", thinking: "секрет")
    _ = try? await client?.chat(messages: [outboundMessage])
    let outboundRequest = await mock.requests.last
    let outboundBody = outboundRequest?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let outboundMessages = outboundBody?["messages"] as? [[String: Any]]
    let thinkingNotEncoded = outboundMessages?.first?["thinking"] == nil
    let collector = OllamaStreamCollector { _ in }
    try? await collector.accept(Data("{\"message\":{\"role\":\"assistant\",\"thinking\":\"думаю\"},\"done\":false}".utf8))
    try? await collector.accept(Data("{\"message\":{\"role\":\"assistant\",\"content\":\"\",\"thinking\":\" ещё\"},\"done\":true,\"done_reason\":\"length\"}".utf8))
    let streamed = try? await collector.result()
    return [
        ("Ollama rejects external and invalid endpoints", endpoints && blockedDirect),
        ("Ollama request has local endpoint and model options", payload && result?.content == "Привет"),
        ("Ollama uses configured request timeout and num_predict", customRequest?.timeoutInterval == 47 && customOptions?["num_predict"] as? Int == 1024),
        ("Ollama sends think, top_p and top_k", customBody?["think"] as? Bool == true
            && (customOptions?["top_p"] as? Double) == 0.9 && (customOptions?["top_k"] as? Int) == 50),
        ("Ollama supports tool calls without content", call?.toolCalls?.first?.function.name == "system_stats" && call?.content == "" && call?.toolCalls?.first?.id == "call-1"),
        ("Ollama accepts string tool arguments and keeps correlation id", stringCall?.toolCalls?.first?.id == "call-2" && stringCall?.toolCalls?.first?.function.arguments["path"] == .string("/tmp/x")),
        ("Ollama handles malformed response and missing model", invalid && notFound),
        ("Ollama cancellation propagates", cancelled),
        ("Ollama rejects oversized responses", oversized),
        ("Ollama marks done_reason length as truncated", truncatedReply?.truncated == true),
        ("Ollama readiness validates tags response", ready),
        ("Ollama distinguishes timeout, unavailable server and loaded model", timeout && unavailable && loaded && OllamaError.timeout.localizedDescription != OllamaError.unavailable.localizedDescription),
        ("Ollama transport bounds a stalled response", boundedWait),
        ("image payload is sent as Ollama base64 images", imagePayload == ["AQID"]),
        ("Ollama decodes thinking-only reply and done reason", thinkingReply?.content == ""
            && thinkingReply?.thinking == "размышление" && thinkingReply?.doneReason == "length"
            && thinkingReply?.truncated == true),
        ("Ollama does not encode thinking into requests", thinkingNotEncoded),
        ("stream collector keeps thinking separate from content", streamed?.content == ""
            && streamed?.thinking == "думаю ещё" && streamed?.doneReason == "length"),
    ]
}
