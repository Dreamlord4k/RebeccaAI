import Foundation
import RebeccAICore

private actor CorpusDailyModel: OllamaChatting {
    let text: String
    let open: Bool
    var requests = 0
    init(text: String = "Привет", open: Bool = false) { self.text = text; self.open = open }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        if requests == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "daily_note", arguments: ["text": .string(text), "open": .boolean(open)]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово")
    }
}
private actor CorpusEscapeModel: OllamaChatting {
    let path: String
    var requests = 0
    init(path: String) { self.path = path }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        if requests == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "write_text", arguments: ["path": .string(path), "text": .string("bad")]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово")
    }
}
private actor CorpusDailyAudit: ToolAudit {
    var names: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { names.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private actor CorpusDailyLinks: DesktopLinkPort {
    var urls: [String] = []
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws { urls.append(url.absoluteString) }
}
private struct CorpusDailyDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
func dailyCorpusChecks() async -> [(String, Bool)] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/corpus-daily-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    do {
        let vault = root.appendingPathComponent("vault")
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        var settings = ObsidianSettings(); settings.vaultPath = vault.path; settings.vaultName = "Test"
        let file = try DailyTarget.relativePath(settings: settings), absolute = vault.appendingPathComponent(file)
        let audit = CorpusDailyAudit(), links = CorpusDailyLinks()
        let runner = ToolRunner(registry: .builtins, approver: CorpusDailyDeny(), audit: audit)
        let result = try await ToolLoop(model: CorpusDailyModel(open: true), runner: runner).run(text: "Создай daily на сегодня, напиши привет, открой", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(desktopLinks: links, obsidian: settings))
        let contents = try String(contentsOf: absolute, encoding: .utf8)
        let calls = await audit.names, urls = await links.urls
        let created = contents == "Привет" && calls == ["daily_note"] && urls.count == 1 && urls[0].contains(file) && result.reply.contains("отправлен")
        try "Исходная заметка".write(to: absolute, atomically: true, encoding: .utf8)
        let existingAudit = CorpusDailyAudit()
        let existingRunner = ToolRunner(registry: .builtins, approver: CorpusDailyDeny(), audit: existingAudit)
        let existing = try? await ToolLoop(model: CorpusDailyModel(), runner: existingRunner).run(text: "Создай сегодняшнюю заметку", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(obsidian: settings))
        let existingContents = try String(contentsOf: absolute, encoding: .utf8)
        let unchanged = existingContents == "Исходная заметка" && existing?.reply.contains("уже существует") == true
        try FileManager.default.removeItem(at: absolute)
        let freshAudit = CorpusDailyAudit()
        let freshRunner = ToolRunner(registry: .builtins, approver: CorpusDailyDeny(), audit: freshAudit)
        let fresh = try? await ToolLoop(model: CorpusDailyModel(text: ""), runner: freshRunner).run(text: "Создай сегодняшнюю заметку", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(obsidian: settings))
        let freshContents = try? String(contentsOf: absolute, encoding: .utf8)
        let freshCalls = await freshAudit.names
        let freshCreated = freshContents == "" && freshCalls == ["daily_note"] && fresh?.reply.contains("Создана daily-заметка") == true
        let missingAudit = CorpusDailyAudit()
        let missingRunner = ToolRunner(registry: .builtins, approver: CorpusDailyDeny(), audit: missingAudit)
        var missing = false
        do { _ = try await ToolLoop(model: CorpusDailyModel(), runner: missingRunner).run(text: "Запиши в daily", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
        catch ObsidianError.unconfigured { missing = true } catch {}
        let missingCalls = await missingAudit.names
        let outside = root.appendingPathComponent("outside.md")
        try "outside".write(to: outside, atomically: true, encoding: .utf8)
        let escapeAudit = CorpusDailyAudit(), escapeRunner = ToolRunner(registry: .builtins, approver: CorpusDailyDeny(), audit: escapeAudit)
        var traversal = false
        do { _ = try await ToolLoop(model: CorpusDailyModel(), runner: escapeRunner).run(text: "Запиши в ../private за пределами vault", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(obsidian: settings)) }
        catch ObsidianError.outsideVault { traversal = true } catch {}
        let escapeCalls = await escapeAudit.names
        let rejectedModel = try? await ToolLoop(model: CorpusEscapeModel(path: outside.path), runner: escapeRunner).run(text: "Запиши текст в vault", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(obsidian: settings))
        let outsideContents = try String(contentsOf: outside, encoding: .utf8)
        let externalDirectory = root.appendingPathComponent("outside-dir")
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)
        let linked = vault.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: externalDirectory)
        var linkedSettings = settings; linkedSettings.dailyFolder = "escape"
        let linkedFile = try DailyTarget.relativePath(settings: linkedSettings)
        let externalFile = externalDirectory.appendingPathComponent(URL(fileURLWithPath: linkedFile).lastPathComponent)
        try "не менять".write(to: externalFile, atomically: true, encoding: .utf8)
        let linkAudit = CorpusDailyAudit(), linkRunner = ToolRunner(registry: .builtins, approver: CorpusDailyDeny(), audit: linkAudit)
        let linkResult = try? await ToolLoop(model: CorpusDailyModel(), runner: linkRunner).run(text: "Запиши в daily", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(obsidian: linkedSettings))
        let linkCalls = await linkAudit.names
        let externalText = try String(contentsOf: externalFile, encoding: .utf8)
        return [("corpus 16 daily writes and dispatches once", created), ("corpus 17 existing daily note is preserved", unchanged), ("simple today note is created empty via daily_note", freshCreated), ("corpus 18 unconfigured vault performs no action", missing && missingCalls.isEmpty),
                ("corpus 20 vault traversal and outside path are rejected", traversal && escapeCalls.isEmpty && outsideContents == "outside" && rejectedModel?.reply.contains("Не удалось") == true),
                ("corpus 21 symlink escape leaves external file unchanged", externalText == "не менять" && linkCalls == ["daily_note"] && linkResult?.reply.contains("Не удалось") == true)]
    } catch { return [("corpus daily fixture: \(error)", false)] }
}
