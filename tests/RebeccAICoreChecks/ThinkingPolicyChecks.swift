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

func thinkingPolicyChecks() async -> [(String, Bool)] {
    let short = ThinkingPolicy.decide(text: "Привет")
    let explicit = ThinkingPolicy.decide(text: "Подумай и сравни два подхода")
    let math = ThinkingPolicy.decide(text: "Сколько будет 17 * 23?")
    let why = ThinkingPolicy.decide(text: "Почему небо синее? Объясни подробно и сравни варианты.")
    let code = ThinkingPolicy.decide(text: "В коде ошибка, помоги разобраться. Почему так?")
    let fast = ThinkingPolicy.decide(text: "Быстро, как дела?")
    let always = ThinkingPolicy.decide(text: "Привет", mode: .always)
    let never = ThinkingPolicy.decide(text: "Подумай и объясни", mode: .never)
    let history = ConversationHistory()
    let withAttachment = ThinkingPolicy.decide(text: "Что здесь?",
        attachments: [ChatAttachment(kind: .image, displayName: "x.png", mimeType: "image/png", byteCount: 1)])
    let capture = ThinkingCapture()
    let loop = ToolLoop(model: capture, runner: AttachmentNoRunnerForThinking())
    var genericSettings = ModelSettings()
    genericSettings.name = "qwen3:8b"
    genericSettings.capabilities = thinkingCapabilities("qwen3:8b")
    _ = try? await loop.run(text: "Привет", history: history, settings: genericSettings, context: ToolContext())
    _ = try? await loop.run(text: "Сколько будет 2+2?", history: history, settings: genericSettings, context: ToolContext())
    let flags = await capture.flags
    return [
        ("thinking simple greeting is off", !short.enabled && short.score < 0),
        ("thinking explicit request is on", explicit.enabled && explicit.reasons.contains("explicit_think")),
        ("thinking math is on", math.enabled && math.reasons.contains("math")),
        ("thinking why/explain is on", why.enabled),
        ("thinking code/error is on", code.enabled),
        ("thinking fast override is off", !fast.enabled && fast.reasons.contains("explicit_fast")),
        ("thinking always/never modes", always.enabled && !never.enabled),
        ("thinking attachments add score", withAttachment.score >= 1),
        ("tool loop chat uses policy flags", flags.count == 2 && flags[0] == false && flags[1] == true),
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
    return [("action route forces thinking", flags.first == true)]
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
    let qwenChat = chatSettings.first?.think == false && chatSettings.first?.numPredict == qwen.numPredictChat

    let actionCapture = ThinkingCapture()
    let actionLoop = ToolLoop(model: actionCapture,
                              runner: ToolRunner(registry: .builtins, approver: ThinkingDeny(), audit: NoAuditForThinking()))
    var qwenAction = ModelSettings()
    qwenAction.name = "qwen3.5:9b-q4_K_M"
    qwenAction.capabilities = thinkingCapabilities(qwenAction.name)
    _ = try? await actionLoop.run(text: "Покажи три процесса по CPU", history: ConversationHistory(),
                                  settings: qwenAction, context: ToolContext(system: ThinkingSystem()))
    let actionSettings = await actionCapture.settingsSeen
    let qwenActionOK = actionSettings.first?.think == true && actionSettings.first?.numPredict == qwenAction.numPredictAction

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
        ("Qwen3.5 chat forces think off and keeps chat budget", qwenChat),
        ("Qwen3.5 action keeps think on and action budget", qwenActionOK),
        ("unknown non-thinking model disables thinking", capabilityProbe),
        ("truncated final answer retries once with 4096", budgetRetry),
    ]
}
