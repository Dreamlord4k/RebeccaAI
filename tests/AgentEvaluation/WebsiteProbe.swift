import Foundation
import RebeccAICore

private actor LinkPort: DesktopLinkPort {
    var urls: [String] = []
    var attempts: [String] = []
    let fail: Bool
    init(fail: Bool = false) { self.fail = fail }
    func openApplication(bundleID: String) async throws { throw DesktopLinkError.unavailable }
    func openURL(_ url: URL) async throws {
        attempts.append(url.absoluteString)
        if fail { throw DesktopLinkError.unavailable }
        urls.append(url.absoluteString)
    }
}
private actor Audit: ToolAudit {
    var calls: [String] = []
    var sources: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { calls.append(name); sources.append(source.rawValue) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private actor History: BrowserHistoryPort {
    var calls = 0
    func findWebsites(named name: String) async -> BrowserHistoryResult {
        calls += 1
        let candidates = ["https://example.com/one", "https://example.org/two"].map {
            TargetCandidate(id: $0, label: "курс", kind: .website, source: .browserHistory, address: $0)
        }
        return BrowserHistoryResult(candidates: candidates, unavailable: false)
    }
}
private struct EmptyApps: ApplicationTargetPort {
    func findApplications(named name: String) async -> ApplicationCatalogResult { ApplicationCatalogResult(candidates: [], inaccessibleDirectories: []) }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus { throw DesktopLinkError.unavailable }
}
private struct Deny: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { false }
}
private actor ScriptedModel: OllamaChatting {
    let target: String
    var count = 0
    init(target: String) { self.target = target }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        if target.isEmpty { return OllamaMessage(role: "assistant", content: "Уточни адрес.") }
        if count == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_site", arguments: ["name": .string(target)]))])
        }
        return OllamaMessage(role: "assistant", content: "Передала адрес браузеру.")
    }
}
private actor WebsiteModelCounter: OllamaChatting {
    let model: any OllamaChatting
    var count = 0
    init(_ model: any OllamaChatting) { self.model = model }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        return try await model.chat(messages: messages, tools: tools, settings: settings)
    }
}
@main struct WebsiteProbe {
    static func main() async {
        do { try await run() }
        catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    private static func run() async throws {
        guard CommandLine.arguments.count == 5, ["01", "02", "03", "04", "05", "07", "08"].contains(CommandLine.arguments[1]),
              ["deterministic", "live"].contains(CommandLine.arguments[2]) else { throw ConversationError.invalidTurn }
        let id = CommandLine.arguments[1], mode = CommandLine.arguments[2], input = CommandLine.arguments[3]
        let links = LinkPort(fail: id == "08"), audit = Audit()
        let targets = ["01": "ulearn", "02": "https://example.com/a", "03": "", "04": "курс", "05": "курс", "07": "file:///tmp/test", "08": "ulearn"]
        let model = WebsiteModelCounter(mode == "live" ? try RetryModel() : ScriptedModel(target: targets[id]!))
        guard let base = ProcessInfo.processInfo.environment["REBECCAI_CHECK_DIR"] else { throw ConversationError.invalidTurn }
        let root = URL(fileURLWithPath: base, isDirectory: true).appendingPathComponent("website-" + id, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let ports = R1Ports(root: root, ambiguous: false), boundaryAudit = R1Audit()
        let runner = R1ConfinedRunner(runner: ToolRunner(registry: .builtins, approver: Deny(), audit: audit), root: root, audit: boundaryAudit)
        let history = History()
        var obsidian = ObsidianSettings(); obsidian.vaultPath = root.path; obsidian.vaultName = "Fixture"
        let context = ToolContext(system: ports, files: ports, desktopFiles: ports, desktopLinks: links,
                                  siteAliases: [SiteAlias(name: "ulearn", url: "https://ulearn.me")],
                                  applicationTargets: (id == "04" || id == "05") ? EmptyApps() : ports,
                                  obsidian: obsidian, shell: ports, browserHistory: (id == "04" || id == "05") ? history : nil)
        var reply = "", outcome = "answered", dispatchedBeforeChoice = false, aliasSaved = false, followupModelRequests = 0
        do {
            reply = try await ToolLoop(model: model, runner: runner).run(text: input, history: ConversationHistory(), settings: ComparisonProfile.settings(), context: context).reply
        } catch let choice as WebsiteChoiceRequired {
            outcome = "needs_clarification"
            if (id == "04" || id == "05"), choice.candidates.count == 2 {
                dispatchedBeforeChoice = !(await links.urls).isEmpty
                let selected = choice.candidates[1]
                _ = try await runner.invoke(name: "open_url", arguments: ["url": .string(selected.address)], source: .historySelection, context: context)
                outcome = "selected_second"
                if id == "05" {
                    var userSettings = Settings()
                    try userSettings.setSiteAlias(name: "курс", url: selected.address)
                    aliasSaved = WebsiteResolver.resolve("курс", aliases: userSettings.effectiveSiteAliases) == .resolved(URL(string: selected.address)!)
                    let saved = ToolContext(system: ports, files: ports, desktopFiles: ports, desktopLinks: links,
                                            siteAliases: userSettings.effectiveSiteAliases, applicationTargets: ports,
                                            obsidian: obsidian, shell: ports, browserHistory: history)
                    let againModel = WebsiteModelCounter(mode == "live" ? try RetryModel() : ScriptedModel(target: "курс"))
                    let before = await history.calls
                    _ = try await ToolLoop(model: againModel, runner: runner).run(text: CommandLine.arguments[4], history: ConversationHistory(), settings: ComparisonProfile.settings(), context: saved)
                    followupModelRequests = await againModel.count
                    guard await history.calls == before else { throw ConversationError.invalidTurn }
                    outcome = "selected_and_remembered"
                }
            }
        }
        catch { outcome = "failed"; reply = error.localizedDescription }
        let urls = await links.urls, attempts = await links.attempts, calls = await audit.calls, sources = await audit.sources, modelRequests = await model.count + followupModelRequests
        let effects = await ports.effects
        let blocked = await boundaryAudit.outcomes.filter { $0.hasPrefix("harness_rejected_outside:") }
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: root.path).sorted()) ?? []
        let output: ToolValue = .object(["effects": .array(effects.map(ToolValue.string)), "blocked": .array(blocked.map(ToolValue.string)), "entries": .array(entries.map(ToolValue.string)), "reply": .string(reply), "outcome": .string(outcome), "modelRequests": .integer(modelRequests), "dispatchedBeforeChoice": .boolean(dispatchedBeforeChoice), "aliasSaved": .boolean(aliasSaved), "calls": .array(calls.map(ToolValue.string)), "sources": .array(sources.map(ToolValue.string)), "urls": .array(urls.map(ToolValue.string)), "attempts": .array(attempts.map(ToolValue.string))])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
