import Foundation
import RebeccAICore

private actor ThinkingCapture: OllamaChatting {
    var flags: [Bool] = []
    var settingsSeen: [ModelSettings] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        flags.append(settings.think)
        settingsSeen.append(settings)
        return OllamaMessage(role: "assistant", content: "Ответ")
    }
}

private func thinkingCapabilities(_ model: String = "test", thinking: Bool = true,
                                  contextTokens: Int? = nil) -> ModelCapabilities {
    ModelCapabilities(model: model, isKnown: true, thinking: thinking, vision: false,
                      audio: false, tools: true, contextTokens: contextTokens, version: "test")
}

private func decideKnown(_ text: String, mode: ThinkingMode = .auto,
                         override: ThinkingMode? = nil,
                         capabilities: ModelCapabilities? = nil) -> ThinkingDecision {
    ThinkingPolicy.decide(text: text, mode: mode, override: override,
                          capabilities: capabilities ?? thinkingCapabilities())
}

func thinkingPolicyChecks() async -> [(String, Bool)] {
    let short = decideKnown("Привет")
    let explicit = decideKnown("Подумай и сравни два подхода")
    let math = decideKnown("Сколько будет 17 * 23?")
    let wordProblem = decideKnown("На складе было 240 деталей. Первая линия расходует 7 деталей в час, вторая — 5. Сначала 2 часа работала только первая, затем обе вместе ещё 4 часа. Сколько деталей осталось?")
    let why = decideKnown("Почему небо синее? Объясни подробно и сравни варианты.")
    let code = decideKnown("В коде ошибка, помоги разобраться. Почему так?")
    let fast = decideKnown("Быстро, как дела?")
    let always = decideKnown("Привет", mode: .always)
    let never = decideKnown("Подумай и объясни", mode: .never)
    let history = ConversationHistory()
    let uiThink = decideKnown("Привет", override: .always)
    let uiFast = decideKnown("Докажи, что сумма первых n нечётных чисел равна n².", override: .never)
    let uiBeatsGlobal = decideKnown("Докажи, что сумма первых n нечётных чисел равна n².",
                                    mode: .always, override: .never)
    let globalBeatsText = decideKnown("Быстро, привет", mode: .always)
    let globalNever = decideKnown("Подумай и докажи", mode: .never)
    let unsupported = decideKnown("Подумай и объясни", override: .always,
                                  capabilities: thinkingCapabilities("plain", thinking: false))
    let unknown = ThinkingPolicy.decide(text: "Подумай и объясни", override: .always, capabilities: nil)

    let capture = ThinkingCapture()
    let loop = ToolLoop(model: capture, runner: AttachmentNoRunnerForThinking())
    var genericSettings = ModelSettings()
    genericSettings.name = "custom-thinker"
    genericSettings.capabilities = thinkingCapabilities("custom-thinker")
    _ = try? await loop.run(text: "Привет", history: history, settings: genericSettings, context: ToolContext())
    _ = try? await loop.run(text: "Докажи, что сумма первых n нечётных чисел равна n².",
                            history: history, settings: genericSettings, context: ToolContext())
    let flags = await capture.flags

    let withRealAttachment = ThinkingPolicy.decide(
        text: "Что здесь?",
        attachments: [ChatAttachment(kind: .image, displayName: "x.png", mimeType: "image/png", byteCount: 1)],
        capabilities: thinkingCapabilities()
    )

    return [
        ("simple greeting stays fast", !short.enabled && short.score == 0),
        ("direct think request is on", explicit.enabled && explicit.reasons.contains("direct_think")
            && explicit.origin == .textRequest),
        ("simple arithmetic stays fast", !math.enabled && !math.reasons.contains("arithmetic_word_problem")),
        ("word problem is thinking", wordProblem.enabled && wordProblem.reasons.contains("arithmetic_word_problem")),
        ("why/compare is thinking", why.enabled),
        ("code/error is thinking", code.enabled),
        ("direct fast request is off", !fast.enabled && fast.reasons.contains("direct_fast")),
        ("always/never modes", always.enabled && !never.enabled),
        ("attachments do not add thinking", !withRealAttachment.enabled
            && withRealAttachment.score == 0),
        ("UI override beats global and auto", uiThink.enabled && uiThink.origin == .uiOverride
            && uiThink.origin.title == "выбор сообщения"
            && !uiFast.enabled && !uiBeatsGlobal.enabled),
        ("global mode beats automatic text request", globalBeatsText.enabled && !globalNever.enabled),
        ("unsupported/unknown thinking is blocked visibly", !unsupported.enabled && unsupported.requested
            && unsupported.reasons.contains("model_without_thinking")
            && !unknown.enabled && unknown.reasons.contains("capabilities_unknown")),
        ("tool loop payload follows the single policy", flags.count == 2 && flags[0] == false && flags[1] == true),
    ]
}

private struct AttachmentNoRunnerForThinking: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        throw ToolRunnerError.unknownTool
    }
}

private struct ThinkingDeny: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { false }
}

private actor ThinkingSystem: SystemPort {
    func statistics() async throws -> SystemSnapshot {
        SystemSnapshot(cpuPercent: nil, memoryUsedBytes: nil, memoryTotalBytes: nil, diskAvailableBytes: nil,
                       diskTotalBytes: nil, batteryPercent: nil, onBattery: nil)
    }
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] {
        [ProcessSnapshot(pid: 1, name: "A", cpuPercent: 1, memoryBytes: 1)]
    }
}

func thinkingActionChecks() async -> [(String, Bool)] {
    let model = ThinkingCapture()
    let runner = ToolRunner(registry: .builtins, approver: ThinkingDeny(), audit: NoAuditForThinking())
    let loop = ToolLoop(model: model, runner: runner)
    var settings = ModelSettings()
    settings.capabilities = thinkingCapabilities(settings.name)
    _ = try? await loop.run(text: "Покажи три процесса по CPU", history: ConversationHistory(),
                            settings: settings, context: ToolContext(system: ThinkingSystem()))
    let flags = await model.flags
    return [("simple action route stays fast", flags.first == false)]
}

private struct NoAuditForThinking: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

private actor BudgetRetryModel: OllamaChatting {
    var settingsSeen: [ModelSettings] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        settingsSeen.append(settings)
        if settingsSeen.count == 1 {
            return OllamaMessage(role: "assistant", content: "обрезано", truncated: true, doneReason: "length")
        }
        return OllamaMessage(role: "assistant", content: "полный ответ")
    }
}

func qwen35ProfileChecks() async -> [(String, Bool)] {
    let chatCapture = ThinkingCapture()
    let chatLoop = ToolLoop(model: chatCapture, runner: AttachmentNoRunnerForThinking())
    var qwen = ModelSettings()
    qwen.name = "qwen3.5:9b-q4_K_M"
    qwen.thinkingMode = .always
    qwen.capabilities = thinkingCapabilities(qwen.name)
    _ = try? await chatLoop.run(text: "Привет, как дела?", history: ConversationHistory(),
                                settings: qwen, context: ToolContext())
    let chatSettings = await chatCapture.settingsSeen
    let qwenChat = chatSettings.first?.think == true && chatSettings.first?.numPredict == qwen.numPredictChat

    let actionCapture = ThinkingCapture()
    let actionLoop = ToolLoop(model: actionCapture,
                              runner: ToolRunner(registry: .builtins, approver: ThinkingDeny(), audit: NoAuditForThinking()))
    var qwenAction = ModelSettings()
    qwenAction.name = "qwen3.5:9b-q4_K_M"
    qwenAction.capabilities = thinkingCapabilities(qwenAction.name)
    _ = try? await actionLoop.run(text: "Покажи три процесса по CPU", history: ConversationHistory(),
                                  settings: qwenAction, context: ToolContext(system: ThinkingSystem()))
    let actionSettings = await actionCapture.settingsSeen
    let qwenActionOK = actionSettings.first?.think == false && actionSettings.first?.numPredict == qwenAction.numPredictAction

    let nonThinkingCapture = ThinkingCapture()
    let nonThinkingLoop = ToolLoop(model: nonThinkingCapture,
                                   runner: ToolRunner(registry: .builtins, approver: ThinkingDeny(), audit: NoAuditForThinking()))
    var other = ModelSettings()
    other.name = "llama3.2:3b"
    other.capabilities = thinkingCapabilities(other.name, thinking: false)
    _ = try? await nonThinkingLoop.run(text: "Покажи три процесса по CPU", history: ConversationHistory(),
                                       settings: other, context: ToolContext(system: ThinkingSystem()))
    let nonThinkingSettings = await nonThinkingCapture.settingsSeen
    let capabilityProbe = nonThinkingSettings.first?.think == false

    let budgetModel = BudgetRetryModel()
    let budgetLoop = ToolLoop(model: budgetModel, runner: AttachmentNoRunnerForThinking())
    var budgetInput = ModelSettings()
    budgetInput.capabilities = thinkingCapabilities(budgetInput.name)
    let budgetResult = try? await budgetLoop.run(text: "Ответь коротко", history: ConversationHistory(),
                                                 settings: budgetInput, context: ToolContext())
    let budgetSettings = await budgetModel.settingsSeen
    let budgetRetry = budgetResult?.reply == "полный ответ" && budgetSettings.count == 2
        && budgetSettings.last?.numPredict == 4096 && budgetSettings.last?.think == false

    return [
        ("global always is not canceled by the Qwen profile", qwenChat),
        ("simple action stays fast with the action budget", qwenActionOK),
        ("unsupported model disables thinking", capabilityProbe),
        ("truncated final answer retries once with 4096", budgetRetry),
    ]
}
