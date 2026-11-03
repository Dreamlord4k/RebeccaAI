import Foundation
import RebeccAICore

private actor TargetIntentModel: OllamaChatting {
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        throw OllamaError.unavailable
    }
}

private actor TargetIntentDesktop: DesktopFilePort, DesktopLinkPort {
    var opened: [String] = []
    var revealed: [String] = []
    var urls: [String] = []
    func openFile(at path: String) async throws { opened.append(path) }
    func revealInFinder(at path: String) async throws { revealed.append(path) }
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws { urls.append(url.absoluteString) }
}

private actor TargetIntentHistory: BrowserHistoryPort {
    var calls = 0
    func findWebsites(named name: String) async -> BrowserHistoryResult {
        calls += 1
        return BrowserHistoryResult(candidates: [], unavailable: false)
    }
}

private actor TargetIntentApps: ApplicationTargetPort {
    var launches = 0
    func findApplications(named name: String) async -> ApplicationCatalogResult {
        let app = TargetCandidate(id: "xcode", label: "Xcode", kind: .application, source: .applicationCatalog,
                                  address: "/Applications/Xcode.app", bundleIdentifier: "com.apple.dt.Xcode")
        return ApplicationCatalogResult(candidates: name.lowercased() == "code" ? [app] : [], inaccessibleDirectories: [])
    }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus {
        launches += 1
        return ApplicationLaunchStatus(processID: 1, isActive: true)
    }
}

private struct TargetIntentAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct TargetIntentDeny: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { false }
}

func openTargetChecks() async -> [(String, Bool)] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/open-target-\(UUID().uuidString)")
    let vault = root.appendingPathComponent("vault")
    let file = root.appendingPathComponent("document.txt")
    let note = vault.appendingPathComponent("test.md")
    defer { try? FileManager.default.removeItem(at: root) }
    do {
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        try "document".write(to: file, atomically: true, encoding: .utf8)
        try "note".write(to: note, atomically: true, encoding: .utf8)
        var settings = ObsidianSettings(); settings.vaultPath = vault.path; settings.vaultName = "Test"
        let desktop = TargetIntentDesktop()
        let history = TargetIntentHistory()
        let context = ToolContext(desktopFiles: desktop, desktopLinks: desktop, obsidian: settings,
                                  browserHistory: history)
        let runner = ToolRunner(registry: .builtins, approver: TargetIntentDeny(), audit: TargetIntentAudit())
        let fileResult = try? await ToolLoop(model: TargetIntentModel(), runner: runner).run(
            text: "Открой файл \(file.path)", history: ConversationHistory(), settings: ModelSettings(), context: context)
        let noteResult = try? await ToolLoop(model: TargetIntentModel(), runner: runner).run(
            text: "Открой заметку test", history: ConversationHistory(), settings: ModelSettings(), context: context)
        let folderResult = try? await ToolLoop(model: TargetIntentModel(), runner: runner).run(
            text: "Открой папку \(vault.path)", history: ConversationHistory(), settings: ModelSettings(), context: context)
        let opened = await desktop.opened
        let revealed = await desktop.revealed
        let urls = await desktop.urls
        let historyCalls = await history.calls
        let apps = TargetIntentApps()
        var codeChoice = false
        do {
            _ = try await ToolLoop(model: TargetIntentModel(), runner: runner).run(
                text: "Открой Code", history: ConversationHistory(), settings: ModelSettings(),
                context: ToolContext(applicationTargets: apps))
        } catch let choice as ApplicationChoiceRequired { codeChoice = choice.candidates.map(\.label) == ["Xcode"] } catch {}
        let codeLaunches = await apps.launches
        return [
            ("file target opens the requested document", fileResult?.reply.contains("Документ открыт") == true && opened == [file.path]),
            ("note target opens the vault note instead of an app", noteResult?.reply.contains("Obsidian") == true && urls.count == 1 && urls[0].contains("obsidian://open")),
            ("folder target is revealed in Finder", folderResult?.reply.contains("Показано в Finder") == true && revealed == [vault.path]),
            ("file, note and folder never read browser history", historyCalls == 0),
            ("fuzzy Code does not launch Xcode without a choice", codeChoice && codeLaunches == 0),
        ]
    } catch { return [("open target fixture: \(error)", false)] }
}
