import Foundation
import RebeccAICore

private actor ThinkingCapture: OllamaChatting {
    var flags: [Bool] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        flags.append(settings.think)
        return OllamaMessage(role: "assistant", content: "Ответ")
    }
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
    _ = try? await loop.run(text: "Привет", history: history, settings: ModelSettings(), context: ToolContext())
    _ = try? await loop.run(text: "Сколько будет 2+2?", history: history, settings: ModelSettings(), context: ToolContext())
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
    _ = try? await loop.run(text: "Покажи три процесса по CPU", history: ConversationHistory(),
                            settings: ModelSettings(), context: ToolContext(system: ThinkingSystem()))
    let flags = await model.flags
    return [("action route forces thinking", flags.first == true)]
}

private struct NoAuditForThinking: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
