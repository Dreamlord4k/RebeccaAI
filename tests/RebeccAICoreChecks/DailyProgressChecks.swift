import Foundation
import RebeccAICore

private actor DailyProgressModel: OllamaChatting {
    var schemaNames: [Set<String>] = []
    let open: Bool
    var requests = 0
    init(open: Bool) { self.open = open }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        let names = Set(tools.compactMap { item -> String? in
            guard case let .object(root) = item, case let .object(function)? = root["function"], case let .string(name)? = function["name"] else { return nil }
            return name
        })
        schemaNames.append(names)
        requests += 1
        if requests == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "daily_note", arguments: ["text": .string("привет"), "open": .boolean(open)]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово")
    }
}

private actor DailyProgressRunner: ToolInvoking {
    var names: [String] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        names.append(name)
        switch name {
        case "daily_note":
            return .object([
                "path": .string("/vault/2026-11-09.md"),
                "relativePath": .string("2026-11-09.md"),
                "created": .boolean(true),
                "opened": .boolean(arguments["open"] == .boolean(true)),
                "message": .string("Создана daily-заметка: /vault/2026-11-09.md."),
            ])
        case "obsidian_open":
            return .object(["urlDispatched": .boolean(true)])
        default:
            return .object([:])
        }
    }
}

func dailyProgressChecks() async -> [(String, Bool)] {
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/progress-\(UUID().uuidString)")
    do { try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true) }
    catch { return [("daily progress fixture", false)] }
    defer { try? FileManager.default.removeItem(at: base) }
    var settings = ObsidianSettings(); settings.vaultPath = base.path; settings.vaultName = "Test"
    let model = DailyProgressModel(open: true), runner = DailyProgressRunner()
    _ = try? await ToolLoop(model: model, runner: runner).run(
        text: "Создай daily, напиши привет и открой", history: ConversationHistory(),
        settings: ModelSettings(), context: ToolContext(obsidian: settings))
    let schemas = await model.schemaNames, calls = await runner.names
    let skippingModel = DailyProgressModel(open: false), skippingRunner = DailyProgressRunner()
    let result = try? await ToolLoop(model: skippingModel, runner: skippingRunner).run(
        text: "Создай daily, напиши привет и открой", history: ConversationHistory(),
        settings: ModelSettings(), context: ToolContext(obsidian: settings))
    let fallbackCalls = await skippingRunner.names
    return [("daily plan offers daily_note and opening",
             schemas.first?.contains("daily_note") == true
                && schemas.first?.contains("obsidian_open") == true
                && calls == ["daily_note"]),
            ("daily finishes requested open when model omits it",
             fallbackCalls == ["daily_note", "obsidian_open"] && result?.reply.contains("отправлен") == true)]
}
