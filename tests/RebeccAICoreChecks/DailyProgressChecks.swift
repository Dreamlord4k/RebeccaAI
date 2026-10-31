import Foundation
import RebeccAICore

private actor DailyProgressModel: OllamaChatting {
    var schemaNames: [Set<String>] = []
    let path: String
    init(path: String) { self.path = path }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        let names = Set(tools.compactMap { item -> String? in
            guard case let .object(root) = item, case let .object(function)? = root["function"], case let .string(name)? = function["name"] else { return nil }
            return name
        })
        schemaNames.append(names)
        switch schemaNames.count {
        case 1:
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "write_text", arguments: ["path": .string(path), "text": .string("привет")]))])
        case 2:
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "obsidian_open", arguments: ["file": .string(path)]))])
        default: return OllamaMessage(role: "assistant", content: "Готово")
        }
    }
}
private actor DailyProgressRunner: ToolInvoking {
    var names: [String] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        names.append(name)
        if name == "write_text", case let .string(path)? = arguments["path"] { return .object(["path": .string(path), "verified": .boolean(true)]) }
        return .object(["urlDispatched": .boolean(true)])
    }
}
func dailyProgressChecks() async -> [(String, Bool)] {
    let vault = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/progress-\(UUID().uuidString)")
    do { try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true) } catch { return [("daily progress fixture", false)] }
    defer { try? FileManager.default.removeItem(at: vault) }
    var settings = ObsidianSettings(); settings.vaultPath = vault.path; settings.vaultName = "Test"
    guard let path = try? DailyTarget.relativePath(settings: settings) else { return [("daily progress target", false)] }
    let model = DailyProgressModel(path: path), runner = DailyProgressRunner()
    _ = try? await ToolLoop(model: model, runner: runner).run(text: "Создай daily, напиши привет и открой", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(obsidian: settings))
    let schemas = await model.schemaNames, calls = await runner.names
    return [("daily expands allowed tools after verified write", schemas.count >= 2 && !schemas[0].contains("obsidian_open") && schemas[1].contains("obsidian_open") && calls == ["write_text", "obsidian_open"])]
}
