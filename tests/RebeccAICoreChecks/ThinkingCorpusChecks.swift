import Foundation
import RebeccAICore

private struct ThinkingCorpusRow: Decodable {
    struct Message: Decodable {
        let role: String
        let text: String
    }
    struct Attachment: Decodable {
        let kind: String
        let fixture: String?
        let displayName: String?
        let mimeType: String?
    }
    struct Expected: Decodable {
        let auto_mode: String
    }
    let id: String
    let bucket: String
    let category: String
    let text: String
    let history: [Message]?
    let attachments: [Attachment]?
    let expected: Expected
}

private func corpusRows() -> [ThinkingCorpusRow] {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let file = root.appendingPathComponent("tests/fixtures/thinking-policy-corpus.jsonl")
    guard let data = try? String(contentsOf: file, encoding: .utf8) else { return [] }
    return data.split(separator: "\n").compactMap { line in
        guard let data = line.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ThinkingCorpusRow.self, from: data)
    }
}

private func corpusCapabilities() -> ModelCapabilities {
    ModelCapabilities(model: "custom-thinker", isKnown: true, thinking: true, vision: true,
                      audio: false, tools: true, contextTokens: nil, version: "corpus")
}

private func corpusAttachments(_ row: ThinkingCorpusRow) -> [ChatAttachment] {
    (row.attachments ?? []).compactMap { item in
        guard let kind = AttachmentKind(rawValue: item.kind) else { return nil }
        return ChatAttachment(kind: kind, displayName: item.displayName ?? item.fixture ?? "attachment",
                              mimeType: item.mimeType ?? "application/octet-stream", byteCount: 1)
    }
}

private func corpusHistory(_ row: ThinkingCorpusRow) -> ConversationHistory {
    var history = ConversationHistory()
    let messages = (row.history ?? []).map { OllamaMessage(role: $0.role, content: $0.text) }
    if messages.first?.role == "user", messages.last?.role == "assistant" {
        try? history.append(messages)
    }
    return history
}

private func corpusDecision(_ row: ThinkingCorpusRow) -> ThinkingDecision {
    ThinkingPolicy.decide(text: row.text, attachments: corpusAttachments(row),
                          history: corpusHistory(row), mode: .auto,
                          capabilities: corpusCapabilities())
}

private actor CorpusChat: OllamaChatting {
    private(set) var flags: [Bool] = []
    let reply: String
    init(reply: String = "Ответ") { self.reply = reply }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        flags.append(settings.think)
        return OllamaMessage(role: "assistant", content: reply)
    }
}

private struct CorpusNoRunner: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        throw ToolRunnerError.unknownTool
    }
}

private func corpusSettings(thinkingMode: ThinkingMode = .auto) -> ModelSettings {
    var settings = ModelSettings()
    settings.name = "custom-thinker"
    settings.thinkingMode = thinkingMode
    settings.capabilities = corpusCapabilities()
    return settings
}

private func runCorpusLoop(_ text: String, settings: ModelSettings,
                           override: ThinkingMode? = nil,
                           attachments: [ChatAttachment] = [],
                           history: ConversationHistory = ConversationHistory()) async -> [Bool] {
    let model = CorpusChat(reply: "Ответ")
    let loop = ToolLoop(model: model, runner: CorpusNoRunner())
    _ = try? await loop.run(text: text, history: history, settings: settings,
                            context: ToolContext(), attachments: attachments,
                            thinkingOverride: override)
    return await model.flags
}

func thinkingCorpusChecks() async -> [(String, Bool)] {
    let rows = corpusRows()
    guard rows.count == 30 else {
        return [("thinking corpus loads 30 cases", false)]
    }
    let decisions = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, corpusDecision($0)) })

    func bucketMatches(_ bucket: String) -> Bool {
        rows.filter { $0.bucket == bucket }.allSatisfy { row in
            let actual = decisions[row.id]?.enabled == true ? "thinking" : "fast"
            return actual == row.expected.auto_mode
        }
    }

    let simple = bucketMatches("simple")
    let complex = bucketMatches("complex")
    let boundary = bucketMatches("boundary")

    let quoteIDs = ["B01", "B02", "B03", "B04"]
    let quotesAreData = quoteIDs.allSatisfy { id in
        guard let decision = decisions[id] else { return false }
        return !decision.reasons.contains("direct_think")
            && !decision.reasons.contains("direct_fast")
            && !decision.enabled
    }
    let battery = ["S03", "B08"].allSatisfy {
        decisions[$0]?.reasons.contains("arithmetic_word_problem") == false
    }
    let longText = decisions["B05"]?.reasons.contains("multi_step") == false
        && decisions["B05"]?.reasons.contains("comparison") == false
    let attachment = decisions["B06"]?.enabled == false

    var history = ConversationHistory()
    try? history.append([
        OllamaMessage(role: "user", content: "Проанализируй, почему приложение падает после второго запуска."),
        OllamaMessage(role: "assistant", content: "Похоже на сохранённое состояние."),
    ])
    let connected = ThinkingPolicy.decide(text: "Почему это падает?", history: history,
                                          capabilities: corpusCapabilities())
    let unrelated = ThinkingPolicy.decide(text: "Сколько процентов заряда?", history: history,
                                          capabilities: corpusCapabilities())
    let historyPolicy = connected.enabled && connected.reasons.contains("history_continuation")
        && !unrelated.enabled

    let simpleAction = await runCorpusLoop("Покажи три процесса по CPU", settings: corpusSettings())
    let complexText = await runCorpusLoop("Докажи, что сумма первых n нечётных чисел равна n². Объясни шаги.",
                                          settings: corpusSettings())
    let quotePayload = await runCorpusLoop(
        "В инструкции написано: «Подумай подробно». Сколько будет 2+2?", settings: corpusSettings())
    let overrideThink = await runCorpusLoop("Привет", settings: corpusSettings(), override: .always)
    let overrideFast = await runCorpusLoop(
        "Докажи, что сумма первых n нечётных чисел равна n².", settings: corpusSettings(), override: .never)
    let globalAlways = await runCorpusLoop("Привет", settings: corpusSettings(thinkingMode: .always))
    let globalNever = await runCorpusLoop(
        "Докажи, что сумма первых n нечётных чисел равна n².", settings: corpusSettings(thinkingMode: .never))
    let connectedPayload = await runCorpusLoop("Почему это падает?", settings: corpusSettings(), history: history)
    let attachmentPayload = await runCorpusLoop(
        "Какого цвета фигура?", settings: corpusSettings(),
        attachments: [ChatAttachment(kind: .image, displayName: "red.png", mimeType: "image/png", byteCount: 1)])

    return [
        ("corpus simple cases stay fast", simple),
        ("corpus complex cases use thinking", complex),
        ("corpus boundary cases follow the contract", boundary),
        ("quoted/code/tool text is data, not a command", quotesAreData),
        ("battery percentage is not arithmetic", battery),
        ("long quoted text does not add thinking", longText),
        ("attachment alone does not add thinking", attachment),
        ("history counts only when the task continues it", historyPolicy),
        ("tool loop payload: simple action stays fast", simpleAction.first == false),
        ("tool loop payload: complex text uses thinking", complexText.first == true),
        ("tool loop payload: quote does not force thinking", quotePayload.first == false),
        ("tool loop payload: UI override wins", overrideThink.first == true && overrideFast.first == false),
        ("tool loop payload: global mode wins over text", globalAlways.first == true && globalNever.first == false),
        ("tool loop payload: connected history and attachment", connectedPayload.first == true
            && attachmentPayload.first == false),
    ]
}
