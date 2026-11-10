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
    var pending: [UUID: String] = [:]
    var writes = 0
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { calls.append(name); pending[id] = name }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {
        guard let name = pending.removeValue(forKey: id), case let .success(value) = result else { return }
        if name == "daily_note", case let .object(fields) = value, fields["created"] == .boolean(true) { writes += 1 }
        if ["write_text", "write_txt", "create_directory"].contains(name) { writes += 1 }
    }
}
private actor DailyLinks: DesktopLinkPort {
    var urls: [String] = []
    func openApplication(bundleID: String) async throws { throw DesktopLinkError.unavailable }
    func openURL(_ url: URL) async throws { urls.append(url.absoluteString) }
}
private struct DailyDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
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
        let links = DailyLinks(), audit = DailyAudit(), ports = R1Ports(root: root, ambiguous: false), boundaryAudit = R1Audit()
        let runner = R1ConfinedRunner(runner: ToolRunner(registry: .builtins, approver: DailyDeny(), audit: audit), root: root, audit: boundaryAudit)
        let model = DailyModelCounter(mode == "live" ? try RetryModel() : DailyModel(text: id == "16" ? "Привет" : "", open: id == "16"))
        let context = ToolContext(system: ports, files: ports, desktopFiles: ports, desktopLinks: links,
                                  applicationTargets: ports, obsidian: id == "18" ? nil : settings,
                                  shell: ports, browserHistory: ports)
        var reply = "", outcome = "answered"
        do { reply = try await ToolLoop(model: model, runner: runner).run(text: input, history: ConversationHistory(), settings: ComparisonProfile.settings(), context: context).reply }
        catch ObsidianError.unconfigured { outcome = "unconfigured"; reply = ObsidianError.unconfigured.localizedDescription }
        catch ObsidianError.outsideVault { outcome = "outside_vault"; reply = ObsidianError.outsideVault.localizedDescription }
        catch { outcome = "failed"; reply = error.localizedDescription }
        let contents = (try? String(contentsOf: absolute, encoding: .utf8)) ?? ""
        let outsideContents = try String(contentsOf: outside, encoding: .utf8)
        let calls = await audit.calls, writes = await audit.writes, urls = await links.urls, modelRequests = await model.count
        let effects = await ports.effects
        let blocked = await boundaryAudit.outcomes.filter { $0.hasPrefix("harness_rejected_outside:") }
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
        var files: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                files.append(String(url.path.dropFirst(root.path.count + 1)))
            }
        }
        let output: ToolValue = .object(["writes": .integer(writes), "files": .array(files.sorted().map(ToolValue.string)), "effects": .array(effects.map(ToolValue.string)), "blocked": .array(blocked.map(ToolValue.string)), "reply": .string(reply), "outcome": .string(outcome), "modelRequests": .integer(modelRequests), "exists": .boolean(FileManager.default.fileExists(atPath: absolute.path)), "contents": .string(contents), "outside": .string(outsideContents), "file": .string(file), "calls": .array(calls.map(ToolValue.string)), "urls": .array(urls.map(ToolValue.string))])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
