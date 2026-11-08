import Foundation
@testable import RebeccAICore

private actor CapabilityProvider: ModelInfoProviding {
    private var infos: [OllamaModelInfo]
    private var failure: OllamaError?
    private(set) var calls = 0

    init(infos: [OllamaModelInfo], failure: OllamaError? = nil) {
        self.infos = infos
        self.failure = failure
    }

    func modelInfo(name: String) async throws -> OllamaModelInfo {
        calls += 1
        if let failure { throw failure }
        guard let info = infos.first else { throw OllamaError.invalidResponse }
        if infos.count > 1 { infos.removeFirst() }
        return info
    }

    func fail(_ error: OllamaError) { failure = error }
    func callCount() -> Int { calls }
}

private actor ModelInfoTransport: OllamaTransport {
    let body: String
    private(set) var requests: [URLRequest] = []
    init(body: String) { self.body = body }
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse {
        requests.append(request)
        return OllamaHTTPResponse(status: 200, data: Data(body.utf8))
    }
    func firstPath() -> String? { requests.first?.url?.path }
}

private actor CapabilityChat: OllamaChatting {
    private(set) var flags: [Bool] = []
    private(set) var settingsSeen: [ModelSettings] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        flags.append(settings.think)
        settingsSeen.append(settings)
        return OllamaMessage(role: "assistant", content: "Ответ")
    }
}

private actor DecisionCapture {
    private(set) var decisions: [ThinkingDecision] = []
    func add(_ decision: ThinkingDecision) { decisions.append(decision) }
}

private struct CapabilityNoRunner: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        throw ToolRunnerError.unknownTool
    }
}

private struct CapabilitySystem: SystemPort {
    func statistics() async throws -> SystemSnapshot {
        SystemSnapshot(cpuPercent: nil, memoryUsedBytes: nil, memoryTotalBytes: nil,
                       diskAvailableBytes: nil, diskTotalBytes: nil, batteryPercent: nil,
                       onBattery: nil)
    }
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] {
        [ProcessSnapshot(pid: 1, name: "A", cpuPercent: 1, memoryBytes: 1)]
    }
}

private func capabilityInfo(_ model: String = "custom-thinker",
                            capabilities: [String]? = ["completion", "thinking", "tools"],
                            context: Int? = 4096, version: String = "v1") -> OllamaModelInfo {
    OllamaModelInfo(model: model, capabilities: capabilities, contextTokens: context,
                    version: version, family: "test")
}

private func capabilitySettings(_ model: String = "custom-thinker",
                                thinking: Bool = true, context: Int? = 4096) -> ModelSettings {
    var settings = ModelSettings()
    settings.name = model
    settings.capabilities = ModelCapabilities(
        model: model, isKnown: true, thinking: thinking, vision: false, audio: false,
        tools: true, contextTokens: context, version: "test"
    )
    return settings
}

func modelCapabilityChecks() async -> [(String, Bool)] {
    let thinking = ModelCapabilities.from(capabilityInfo())
    let textOnly = ModelCapabilities.from(capabilityInfo(capabilities: ["completion"]))
    let unknown = ModelCapabilities.from(capabilityInfo(capabilities: nil))
    let parsing = thinking.isKnown && thinking.thinking && thinking.contextTokens == 4096
        && thinking.version == "v1" && textOnly.isKnown && !textOnly.thinking
        && !unknown.isKnown && !unknown.thinking

    let provider = CapabilityProvider(infos: [
        capabilityInfo(version: "v1"),
        capabilityInfo(capabilities: ["completion"], version: "v2"),
    ])
    let resolver = ModelCapabilityResolver(provider: provider, ttl: 3600)
    let first = await resolver.capabilities(for: "custom-thinker")
    let cached = await resolver.capabilities(for: "custom-thinker")
    let refreshed = await resolver.capabilities(for: "custom-thinker", force: true)
    let callsAfterRefresh = await provider.callCount()
    let caching = first.version == "v1" && cached.version == "v1"
        && refreshed.version == "v2" && !refreshed.thinking && callsAfterRefresh == 2

    await provider.fail(.unavailable)
    let stale = await resolver.capabilities(for: "custom-thinker", force: true)
    let staleCheck = stale.isKnown && stale.stale && stale.reason == "offline" && !stale.thinking

    let offlineProvider = CapabilityProvider(infos: [capabilityInfo()], failure: .unavailable)
    let offlineResolver = ModelCapabilityResolver(provider: offlineProvider)
    let offline = await offlineResolver.capabilities(for: "custom-thinker")
    let offlineCheck = !offline.isKnown && offline.reason == "offline" && !offline.thinking

    var roomy = ModelSettings()
    roomy.contextTokens = 8192
    roomy.numPredictChat = 512
    roomy.numPredictAction = 2048
    let roomyBudget = ModelBudget.resolve(settings: roomy, capabilities: thinking)
    let roomyCheck = roomyBudget.contextTokens == 4096 && roomyBudget.numPredictChat == 512
        && roomyBudget.numPredictAction == 2048 && roomyBudget.clamped

    var overflowing = roomy
    overflowing.numPredictAction = 8000
    let overflowBudget = ModelBudget.resolve(settings: overflowing, capabilities: thinking)
    let overflowCheck = overflowBudget.contextTokens == 4096
        && overflowBudget.maxCompletionTokens == 2048
        && overflowBudget.numPredictAction == 2048 && overflowBudget.clamped

    let noModelBudget = ModelBudget.resolve(settings: roomy, capabilities: nil)
    let noModelCheck = !noModelBudget.clamped && noModelBudget.contextTokens == 8192
        && noModelBudget.numPredictAction == 2048

    let unsupportedModel = CapabilityChat()
    let unsupportedLoop = ToolLoop(model: unsupportedModel, runner: CapabilityNoRunner())
    let unsupportedDecisions = DecisionCapture()
    var unsupportedSettings = capabilitySettings(thinking: false)
    unsupportedSettings.thinkingMode = .always
    _ = try? await unsupportedLoop.run(text: "Привет", history: ConversationHistory(),
                                       settings: unsupportedSettings, context: ToolContext(),
                                       onThinking: { await unsupportedDecisions.add($0) })
    let unsupportedFlags = await unsupportedModel.flags
    let unsupportedReasons = await unsupportedDecisions.decisions
    let unsupported = unsupportedFlags.first == false
        && unsupportedReasons.first?.reasons.contains("model_without_thinking") == true

    let unknownModel = CapabilityChat()
    let unknownLoop = ToolLoop(model: unknownModel, runner: CapabilityNoRunner())
    let unknownDecisions = DecisionCapture()
    var unknownSettings = ModelSettings()
    unknownSettings.name = "qwen3.5:9b-q4_K_M"
    unknownSettings.thinkingMode = .always
    _ = try? await unknownLoop.run(text: "Привет", history: ConversationHistory(),
                                   settings: unknownSettings, context: ToolContext(),
                                   onThinking: { await unknownDecisions.add($0) })
    let unknownFlags = await unknownModel.flags
    let unknownReasons = await unknownDecisions.decisions
    let unknownIsNotNameBased = unknownFlags.first == false
        && unknownReasons.first?.reasons.contains("capabilities_unknown") == true

    let supportedModel = CapabilityChat()
    let supportedLoop = ToolLoop(model: supportedModel, runner: CapabilityNoRunner())
    var supportedSettings = capabilitySettings()
    supportedSettings.thinkingMode = .always
    _ = try? await supportedLoop.run(text: "Привет", history: ConversationHistory(),
                                     settings: supportedSettings, context: ToolContext())
    let supportedFlags = await supportedModel.flags
    let supported = supportedFlags.first == true

    let budgetModel = CapabilityChat()
    let budgetLoop = ToolLoop(model: budgetModel, runner: CapabilityNoRunner())
    var budgetSettings = capabilitySettings()
    budgetSettings.contextTokens = 8192
    budgetSettings.numPredictChat = 8000
    _ = try? await budgetLoop.run(text: "Привет", history: ConversationHistory(),
                                  settings: budgetSettings, context: ToolContext())
    let budgetSeen = await budgetModel.settingsSeen
    let budgetPayload = budgetSeen.first?.contextTokens == 4096
        && budgetSeen.first?.numPredict == 2048

    let transport = ModelInfoTransport(body: """
    {"capabilities":["completion","vision","tools","thinking"],"modified_at":"2026-11-09T10:00:00Z",
     "details":{"family":"test"},"model_info":{"test.context_length":4096}}
    """)
    let client = try? OllamaClient(transport: transport)
    let info = try? await client?.modelInfo(name: "custom-thinker")
    let transportPath = await transport.firstPath()
    let transportCheck = info?.capabilities?.contains("thinking") == true
        && info?.contextTokens == 4096 && info?.version == "2026-11-09T10:00:00Z"
        && info?.family == "test" && transportPath == "/api/show"

    var persisted = ModelSettings()
    persisted.capabilities = thinking
    let encoded = try? JSONEncoder().encode(persisted)
    let decoded = encoded.flatMap { try? JSONDecoder().decode(ModelSettings.self, from: $0) }
    let runtimeOnly = decoded?.capabilities == nil

    return [
        ("capabilities come from runtime list, not model name", parsing),
        ("capability resolver caches per model and refreshes version", caching),
        ("capability resolver keeps stale data on offline refresh", staleCheck && offlineCheck),
        ("budget clamps to model context and reserves prompt room", roomyCheck && overflowCheck && noModelCheck),
        ("unsupported model never receives think", unsupported),
        ("unknown capabilities are not inferred from the model name", unknownIsNotNameBased),
        ("supported model receives think in always mode", supported),
        ("tool loop sends the clamped effective budget", budgetPayload),
        ("Ollama model info reads show endpoint and context length", transportCheck),
        ("runtime capabilities are not persisted in settings", runtimeOnly),
    ]
}
