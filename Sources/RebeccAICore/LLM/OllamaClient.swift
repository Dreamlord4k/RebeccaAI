import Foundation

public struct OllamaMessage: Codable, Equatable, Sendable {
    public let role: String
    public let content: String
    public let toolCalls: [OllamaToolCall]?
    public let toolName: String?
    public let toolCallID: String?
    public let images: [Data]?
    public let telemetry: OllamaTelemetry?
    public let truncated: Bool
    /// Local metadata only; it is not encoded into the Ollama request.
    public let hasAttachments: Bool
    public let attachmentTokenCost: Int
    /// Thinking channel from the response. Decoded for diagnostics and retry
    /// decisions; never encoded back into a request or added to chat history.
    public let thinking: String?
    /// `done_reason` from the response envelope (`stop`, `length`, ...).
    public let doneReason: String?
    enum CodingKeys: String, CodingKey { case role, content, toolCalls = "tool_calls", toolName = "tool_name", toolCallID = "tool_call_id", images }
    private enum ResponseKeys: String, CodingKey { case thinking }
    public init(role: String, content: String, toolCalls: [OllamaToolCall]? = nil, toolName: String? = nil,
                toolCallID: String? = nil, images: [Data]? = nil, telemetry: OllamaTelemetry? = nil,
                truncated: Bool = false, hasAttachments: Bool = false, attachmentTokenCost: Int = 0,
                thinking: String? = nil, doneReason: String? = nil) {
        self.role = role; self.content = content; self.toolCalls = toolCalls; self.toolName = toolName
        self.toolCallID = toolCallID; self.images = images; self.telemetry = telemetry
        self.truncated = truncated; self.hasAttachments = hasAttachments
        self.attachmentTokenCost = attachmentTokenCost; self.thinking = thinking; self.doneReason = doneReason
    }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        role = try container.decode(String.self, forKey: .role)
        content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
        toolCalls = try container.decodeIfPresent([OllamaToolCall].self, forKey: .toolCalls)
        toolName = try container.decodeIfPresent(String.self, forKey: .toolName)
        toolCallID = try container.decodeIfPresent(String.self, forKey: .toolCallID)
        images = try container.decodeIfPresent([Data].self, forKey: .images)
        let response = try decoder.container(keyedBy: ResponseKeys.self)
        thinking = try response.decodeIfPresent(String.self, forKey: .thinking)
        doneReason = nil
        telemetry = nil
        truncated = false
        hasAttachments = images?.isEmpty == false
        attachmentTokenCost = 0
    }
    /// History and request copies must not carry the thinking channel.
    public func withoutThinking() -> OllamaMessage {
        OllamaMessage(role: role, content: content, toolCalls: toolCalls, toolName: toolName,
                      toolCallID: toolCallID, images: images, telemetry: telemetry,
                      truncated: truncated, hasAttachments: hasAttachments,
                      attachmentTokenCost: attachmentTokenCost, thinking: nil, doneReason: doneReason)
    }
}
public struct OllamaToolCall: Codable, Equatable, Sendable {
    public struct Function: Codable, Equatable, Sendable {
        public let name: String
        public let arguments: [String: ToolValue]
        public init(name: String, arguments: [String: ToolValue]) { self.name = name; self.arguments = arguments }
        private enum CodingKeys: String, CodingKey { case name, arguments }
        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            name = try values.decode(String.self, forKey: .name)
            if let object = try? values.decode([String: ToolValue].self, forKey: .arguments) {
                arguments = object
            } else if let string = try values.decodeIfPresent(String.self, forKey: .arguments),
                      let data = string.data(using: .utf8),
                      let object = try? JSONDecoder().decode([String: ToolValue].self, from: data) {
                arguments = object
            } else {
                arguments = [:]
            }
        }
    }
    public let id: String?
    public let function: Function
    public init(id: String? = nil, function: Function) { self.id = id; self.function = function }
    private enum CodingKeys: String, CodingKey { case id, function }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(String.self, forKey: .id)
        function = try values.decode(Function.self, forKey: .function)
    }
}
public enum OllamaError: Error, LocalizedError, Sendable {
    case invalidEndpoint, unavailable, timeout, modelNotFound, incompatible, invalidResponse, invalidStreamLine(Int), responseTooLarge, server(Int)
    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint: "Разрешён только локальный сервер Ollama."
        case .unavailable: "Ollama недоступна. Запустите локальный сервер и повторите."
        case .timeout: "Ollama не ответила вовремя. Загрузка модели может занять время; проверьте журнал перед повтором."
        case .modelNotFound: "Модель не найдена в Ollama. Проверьте имя и установите её локально, например: ollama pull <модель>."
        case .incompatible: "Версия Ollama или модель не поддерживает запрошенные параметры."
        case .invalidResponse: "Ollama вернула некорректный ответ."
        case .invalidStreamLine(let line): "Ollama вернула некорректную строку потока (строка \(line))."
        case .responseTooLarge: "Ответ Ollama превысил допустимый размер."
        case .server(let status): "Ошибка Ollama (HTTP \(status))."
        }
    }
}
public struct OllamaHTTPResponse: Sendable {
    public let status: Int
    public let data: Data
    public init(status: Int, data: Data) { self.status = status; self.data = data }
}
public struct OllamaModelRuntime: Sendable, Equatable {
    public let contextTokens: Int?
    public init(contextTokens: Int?) { self.contextTokens = contextTokens }
}

public struct OllamaModelInfo: Sendable, Equatable {
    public let model: String
    /// Nil means the runtime did not expose a capability list. That is
    /// deliberately different from an empty list, which means "known to have
    /// no optional capabilities".
    public let capabilities: [String]?
    public let contextTokens: Int?
    public let version: String?
    public let family: String?
    public init(model: String, capabilities: [String]?, contextTokens: Int?,
                version: String?, family: String?) {
        self.model = model
        self.capabilities = capabilities
        self.contextTokens = contextTokens
        self.version = version
        self.family = family
    }
}

public struct OllamaLoadedModel: Sendable, Equatable {
    public let name: String
    public let sizeBytes: UInt64?
    public let sizeVRAMBytes: UInt64?
    public let contextTokens: Int?
    public init(name: String, sizeBytes: UInt64?, sizeVRAMBytes: UInt64?, contextTokens: Int?) {
        self.name = name; self.sizeBytes = sizeBytes; self.sizeVRAMBytes = sizeVRAMBytes; self.contextTokens = contextTokens
    }
}
public protocol OllamaTransport: Sendable {
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse
}

public protocol OllamaStreamingTransport: OllamaTransport {
    func stream(_ request: URLRequest, onLine: @escaping @Sendable (Data) async throws -> Void) async throws -> Int
}

public struct OllamaClient: Sendable, ModelInfoProviding {
    private let base: URL
    private let transport: any OllamaTransport
    public init(baseURL: URL = URL(string: "http://127.0.0.1:11434")!, transport: any OllamaTransport = LocalOllamaTransport()) throws {
        guard let c = URLComponents(url: baseURL, resolvingAgainstBaseURL: false), c.scheme == "http",
              ["127.0.0.1", "localhost"].contains(c.host?.lowercased() ?? ""), c.port == 11434,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path.isEmpty || c.path == "/" else { throw OllamaError.invalidEndpoint }
        self.base = URL(string: "http://127.0.0.1:11434")!; self.transport = transport
    }

    /// Trusted internal initializer for the fixed localhost endpoint. Public
    /// endpoint validation remains in the throwing initializer above.
    public init(trustedTransport: any OllamaTransport) {
        self.base = URL(string: "http://127.0.0.1:11434")!
        self.transport = trustedTransport
    }
    public func chat(messages: [OllamaMessage], tools: [ToolValue] = [], settings: ModelSettings = ModelSettings()) async throws -> OllamaMessage {
        guard AgentLimits.timeoutRange.contains(settings.requestTimeoutSeconds) else { throw OllamaError.incompatible }
        let body = ChatRequest(model: settings.name, messages: messages, tools: tools,
                               options: .init(temperature: settings.temperature, num_ctx: settings.contextTokens,
                                              num_predict: settings.numPredict, top_p: settings.topP, top_k: settings.topK),
                               keep_alive: "\(settings.idleSeconds)s", stream: false, think: settings.think)
        let data = try JSONEncoder().encode(body)
        let response = try await send(path: "api/chat", method: "POST", body: data, timeout: TimeInterval(settings.requestTimeoutSeconds))
        do {
            let result = try JSONDecoder().decode(ChatResponse.self, from: response)
            guard result.done, result.message.role == "assistant" else { throw OllamaError.invalidResponse }
            let message = result.message
            return OllamaMessage(role: message.role, content: message.content, toolCalls: message.toolCalls, toolName: message.toolName,
                                 toolCallID: message.toolCallID, images: message.images, telemetry: result.telemetry,
                                 truncated: result.truncated, hasAttachments: message.hasAttachments,
                                 attachmentTokenCost: message.attachmentTokenCost,
                                 thinking: message.thinking, doneReason: result.done_reason)
        } catch let error as OllamaError { throw error }
        catch { throw OllamaError.invalidResponse }
    }

    public func streamChat(messages: [OllamaMessage], settings: ModelSettings,
                           onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        guard AgentLimits.timeoutRange.contains(settings.requestTimeoutSeconds) else { throw OllamaError.incompatible }
        guard let streaming = transport as? any OllamaStreamingTransport else {
            return try await chat(messages: messages, tools: [], settings: settings)
        }
        let body = ChatRequest(model: settings.name, messages: messages, tools: [],
                               options: .init(temperature: settings.temperature, num_ctx: settings.contextTokens,
                                              num_predict: settings.numPredict, top_p: settings.topP, top_k: settings.topK),
                               keep_alive: "\(settings.idleSeconds)s", stream: true, think: settings.think)
        var request = URLRequest(url: base.appendingPathComponent("api/chat"), timeoutInterval: TimeInterval(settings.requestTimeoutSeconds))
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let collector = OllamaStreamCollector(onDelta: onDelta)
        let status: Int
        do { status = try await streaming.stream(request) { line in try await collector.accept(line) } }
        catch is CancellationError { throw CancellationError() }
        catch let error as OllamaError { throw error }
        catch let error as URLError where error.code == .timedOut { throw OllamaError.timeout }
        catch { if Task.isCancelled { throw CancellationError() }; throw OllamaError.unavailable }
        switch status {
        case 200..<300: return try await collector.result()
        case 404: throw OllamaError.modelNotFound
        case 400: throw OllamaError.incompatible
        default: throw OllamaError.server(status)
        }
    }
    public func unload(model: String) async throws {
        struct UnloadRequest: Encodable {
            let model: String
            let messages: [OllamaMessage] = []
            let keep_alive = 0
            let stream = false
        }
        let body = try JSONEncoder().encode(UnloadRequest(model: model))
        _ = try await send(path: "api/chat", method: "POST", body: body, timeout: 10)
    }
    public func readiness() async throws {
        let data = try await send(path: "api/tags", method: "GET", body: nil, timeout: 3)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], json["models"] is [Any] else {
            throw OllamaError.invalidResponse
        }
    }
    public func isModelLoaded(_ name: String) async throws -> Bool {
        try await runningModel(name) != nil
    }
    public func runningModel(_ name: String) async throws -> OllamaModelRuntime? {
        let models = try await runningModels()
        return Self.selected(models, name: name).map { OllamaModelRuntime(contextTokens: $0.contextTokens) }
    }

    public func runningModels() async throws -> [OllamaLoadedModel] {
        let data = try await send(path: "api/ps", method: "GET", body: nil, timeout: 3)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else { throw OllamaError.invalidResponse }
        return models.compactMap { item in
            let name = (item["name"] as? String) ?? (item["model"] as? String)
            guard let name, !name.isEmpty else { return nil }
            let size = (item["size"] as? NSNumber)?.uint64Value
            let vram = (item["size_vram"] as? NSNumber)?.uint64Value
            let length = (item["context_length"] as? Int).flatMap { $0 > 0 ? $0 : nil }
            return OllamaLoadedModel(name: name, sizeBytes: size, sizeVRAMBytes: vram, contextTokens: length)
        }
    }

    public static func selected(_ models: [OllamaLoadedModel], name: String) -> OllamaLoadedModel? {
        let normalized = name.contains(":") ? name : name + ":latest"
        return models.first { $0.name == name || $0.name == normalized }
    }

    /// Reads model metadata from the local runtime. Capabilities are never
    /// inferred from the model name; a missing capability list stays unknown.
    public func modelInfo(name: String) async throws -> OllamaModelInfo {
        struct ShowRequest: Encodable { let model: String }
        let body = try JSONEncoder().encode(ShowRequest(model: name))
        let data = try await send(path: "api/show", method: "POST", body: body, timeout: 5)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OllamaError.invalidResponse
        }
        let capabilities = json["capabilities"] as? [String]
        let info = json["model_info"] as? [String: Any]
        let contextTokens = info?.compactMap { key, value -> Int? in
            guard key.lowercased().hasSuffix(".context_length") else { return nil }
            return (value as? NSNumber)?.intValue
        }.max()
        let details = json["details"] as? [String: Any]
        return OllamaModelInfo(model: name, capabilities: capabilities,
                               contextTokens: contextTokens,
                               version: json["modified_at"] as? String,
                               family: details?["family"] as? String)
    }
    private func send(path: String, method: String, body: Data?, timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: timeout)
        request.httpMethod = method; request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let response: OllamaHTTPResponse
        do { response = try await transport.send(request) }
        catch is CancellationError { throw CancellationError() }
        catch let error as OllamaError { throw error }
        catch let error as URLError where error.code == .timedOut { throw OllamaError.timeout }
        catch { if Task.isCancelled { throw CancellationError() }; throw OllamaError.unavailable }
        guard response.data.count <= AgentLimits.maxOllamaResponseBytes else { throw OllamaError.responseTooLarge }
        switch response.status {
        case 200..<300: return response.data
        case 404: throw OllamaError.modelNotFound
        case 400: throw OllamaError.incompatible
        default: throw OllamaError.server(response.status)
        }
    }
}

private struct ChatRequest: Encodable {
    struct Options: Encodable {
        let temperature: Double
        let num_ctx: Int
        let num_predict: Int
        let top_p: Double?
        let top_k: Int?
    }
    let model: String
    let messages: [OllamaMessage]
    let tools: [ToolValue]
    let options: Options
    let keep_alive: String
    let stream: Bool
    let think: Bool
}
private struct ChatResponse: Decodable {
    let message: OllamaMessage
    let done: Bool
    let done_reason: String?
    let prompt_eval_count: Int?
    let eval_count: Int?
    let eval_duration: Int64?

    var truncated: Bool { done_reason == "length" }

    var telemetry: OllamaTelemetry? {
        guard prompt_eval_count != nil || eval_count != nil || eval_duration != nil else { return nil }
        return OllamaTelemetry(promptTokens: prompt_eval_count, generatedTokens: eval_count, generationNanoseconds: eval_duration)
    }
}
