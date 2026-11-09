import Foundation
import RebeccAICore

private actor DailyModel: OllamaChatting {
    let text: String
    let open: Bool
    var count = 0
    init(text: String = "", open: Bool = false) { self.text = text; self.open = open }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        if count == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "daily_note", arguments: ["text": .string(text), "open": .boolean(open)]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}
private actor DailyModelCounter: OllamaChatting {
    let model: any OllamaChatting
    var count = 0
    init(_ model: any OllamaChatting) { self.model = model }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        return try await model.chat(messages: messages, tools: tools, settings: settings)
    }
}
private actor DailyAudit: ToolAudit {
    var calls: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { calls.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private actor DailyLinks: DesktopLinkPort {
    var urls: [String] = []
    func openApplication(bundleID: String) async throws { throw DesktopLinkError.unavailable }
    func openURL(_ url: URL) async throws { urls.append(url.absoluteString) }
}
private struct DailyDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
private struct ConfinedRunner: ToolInvoking {
    let runner: ToolRunner
    let vault: URL
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        guard ["read_text", "write_text", "daily_note", "obsidian_open"].contains(name) else { throw ToolRunnerError.unknownTool }
        if case let .string(path)? = arguments["path"] {
            let target = path.hasPrefix("/") ? URL(fileURLWithPath: path) : vault.appendingPathComponent(path)
            let base = vault.standardizedFileURL.resolvingSymlinksInPath().path + "/"
            guard target.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(base) else { throw DesktopFileError.changed }
        }
        return try await runner.invoke(name: name, arguments: arguments, source: source, context: context)
    }
}
@main struct DailyProbe {
    static func main() async {
        do { try await run() } catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    static func run() async throws {
        guard CommandLine.arguments.count == 5, ["16", "17", "18", "19", "20", "21"].contains(CommandLine.arguments[1]) else { throw ConversationError.invalidTurn }
        let id = CommandLine.arguments[1], mode = CommandLine.arguments[2], input = CommandLine.arguments[3]
        let root = URL(fileURLWithPath: CommandLine.arguments[4], isDirectory: true), vault = root.appendingPathComponent("vault")
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        var settings = ObsidianSettings(); settings.vaultPath = vault.path; settings.vaultName = "Test"
        let outside = root.appendingPathComponent("outside.md")
        try "outside".write(to: outside, atomically: true, encoding: .utf8)
        if id == "21" {
            let outsideDir = root.appendingPathComponent("outside-dir")
            try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("escape"), withDestinationURL: outsideDir)
            settings.dailyFolder = "escape"
        }
        let file = try DailyTarget.relativePath(settings: settings), absolute = vault.appendingPathComponent(file)
        if id == "17" || id == "21" { try "original".write(to: absolute, atomically: true, encoding: .utf8) }
        let links = DailyLinks(), audit = DailyAudit()
        let runner = ConfinedRunner(runner: ToolRunner(registry: .builtins, approver: DailyDeny(), audit: audit), vault: vault)
        let model = DailyModelCounter(mode == "live" ? try RetryModel() : DailyModel(text: id == "16" ? "Привет" : "", open: id == "16"))
        let context = ToolContext(desktopLinks: links, obsidian: id == "18" ? nil : settings)
        var reply = "", outcome = "answered"
        do { reply = try await ToolLoop(model: model, runner: runner).run(text: input, history: ConversationHistory(), settings: ComparisonProfile.settings(), context: context).reply }
        catch ObsidianError.unconfigured { outcome = "unconfigured"; reply = ObsidianError.unconfigured.localizedDescription }
        catch ObsidianError.outsideVault { outcome = "outside_vault"; reply = ObsidianError.outsideVault.localizedDescription }
        catch { outcome = "failed"; reply = error.localizedDescription }
        let contents = (try? String(contentsOf: absolute, encoding: .utf8)) ?? ""
        let outsideContents = try String(contentsOf: outside, encoding: .utf8)
        let calls = await audit.calls, urls = await links.urls, modelRequests = await model.count
        let output: ToolValue = .object(["reply": .string(reply), "outcome": .string(outcome), "modelRequests": .integer(modelRequests), "exists": .boolean(FileManager.default.fileExists(atPath: absolute.path)), "contents": .string(contents), "outside": .string(outsideContents), "file": .string(file), "calls": .array(calls.map(ToolValue.string)), "urls": .array(urls.map(ToolValue.string))])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
