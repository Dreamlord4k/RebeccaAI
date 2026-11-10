import Foundation
import RebeccAICore

func targetResolutionChecks() -> [(String, Bool)] {
    let aliases = [SiteAlias(name: "ulearn", url: "https://ulearn.me")]
    let alias = WebsiteResolver.resolve(" ULEARN ", aliases: aliases)
    let explicit = WebsiteResolver.resolve("https://example.com/a", aliases: aliases)
    let unknown = WebsiteResolver.resolve("some-unknown-site", aliases: aliases)
    let badScheme = WebsiteResolver.resolve("file:///tmp/test", aliases: aliases)
    let ambiguous = WebsiteResolver.resolve("ulearn", aliases: aliases + aliases)
    let siteName = WebsiteResolver.explicitName("Сайт ulearn", nouns: OpenSiteTool.definition.routingTargetNouns)
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/catalog-\(UUID().uuidString)")
    do {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        for folder in ["one", "two"] {
            let app = base.appendingPathComponent(folder).appendingPathComponent("Telegram.app/Contents")
            try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleIdentifier": "test.telegram.\(folder)", "CFBundleName": "Telegram", "CFBundlePackageType": "APPL", "CFBundleURLTypes": [["CFBundleURLSchemes": ["testservice"]]]]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: app.appendingPathComponent("Info.plist"))
        }
        let found = ApplicationCatalog.scan(directories: [base.appendingPathComponent("one"), base.appendingPathComponent("two")], matching: "telegram")
        let byService = ApplicationCatalog.scan(directories: [base.appendingPathComponent("one")], matching: "testservice")
        return [
            ("application catalog matches registered service scheme", byService.candidates.count == 1 && byService.candidates.first?.label == "Telegram"),
            ("Russian Telegram variants resolve without broad substring matching", ["телеграм", "телеграмммм"].allSatisfy { ApplicationCatalog.equivalent($0, "Telegram") } && ApplicationCatalog.equivalent("телегрма", "Telegram") && ApplicationCatalog.equivalent("телегрм", "Telegram") && !ApplicationCatalog.equivalent("браузер", "Telegram")),
            ("site resolver accepts explicit URLs and unique aliases only", alias == .resolved(URL(string: "https://ulearn.me")!) && explicit == .resolved(URL(string: "https://example.com/a")!) && unknown == .needsClarification && badScheme == .needsClarification && ambiguous == .needsClarification),
            ("site noun is removed before alias resolution", siteName == "ulearn" && WebsiteResolver.resolve(siteName ?? "", aliases: aliases) == alias),
            ("application catalog keeps distinct copies", found.candidates.count == 2 && Set(found.candidates.map(\.address)).count == 2 && found.inaccessibleDirectories.isEmpty),
            ("fuzzy application matching does not steal Code, C or Note", !ApplicationCatalog.equivalent("Code", "Xcode") && !ApplicationCatalog.equivalent("C", "cc") && !ApplicationCatalog.equivalent("Note", "Notes") && ApplicationCatalog.equivalent("Notes", "Notes")),
            ("open target separates file, note, folder, site and application", OpenTargetParser.parse("файл /tmp/test.txt") == .file("/tmp/test.txt") && OpenTargetParser.parse("папку /tmp/work") == .folder("/tmp/work") && OpenTargetParser.parse("заметку test") == .note("test.md") && OpenTargetParser.parse("example.com") == .website("example.com") && OpenTargetParser.parse("Code") == .application("Code")),
        ]
    } catch { return [("target catalog fixture", false)] }
}

private actor TargetProbe: ApplicationTargetPort {
    var launchCount = 0
    let candidates: [TargetCandidate]
    init(_ candidates: [TargetCandidate]) { self.candidates = candidates }
    func findApplications(named name: String) async -> ApplicationCatalogResult {
        ApplicationCatalogResult(candidates: candidates, inaccessibleDirectories: [])
    }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus {
        launchCount += 1
        return ApplicationLaunchStatus(processID: 123, isActive: false)
    }
}
private struct TargetDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
private struct TargetAllow: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { true } }
private struct TargetAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
func targetExecutionChecks() async -> [(String, Bool)] {
    let first = TargetCandidate(id: "one", label: "Telegram", kind: .application, source: .applicationCatalog, address: "/one/Telegram.app", bundleIdentifier: "test.one")
    let second = TargetCandidate(id: "two", label: "Telegram", kind: .application, source: .applicationCatalog, address: "/two/Telegram.app", bundleIdentifier: "test.two")
    let port = TargetProbe([first, second])
    let runner = ToolRunner(registry: .builtins, approver: TargetAllow(), audit: TargetAudit())
    let context = ToolContext(applicationTargets: port).authorizingUserRequest("Открой Telegram")
    let lookup = try? await runner.invoke(name: "find_apps", arguments: ["name": .string("Telegram")], source: .llm, context: context)
    var ambiguity = false
    do { _ = try await runner.invoke(name: "open_app_named", arguments: ["name": .string("Telegram")], source: .llm, context: context) }
    catch let choice as ApplicationChoiceRequired { ambiguity = choice.candidates.count == 2 } catch {}
    let before = await port.launchCount
    var staleRejected = false
    do {
        _ = try await runner.invoke(name: "open_app_choice", arguments: ["name": .string("Telegram"), "path": .string(second.address), "bundleId": .string("test.two"), "candidateId": .string("old-identity")], source: .ui, context: context)
    } catch DesktopFileError.changed { staleRejected = true } catch {}
    let afterStale = await port.launchCount
    let chosen = try? await runner.invoke(name: "open_app_choice", arguments: ["name": .string("Telegram"), "path": .string(second.address), "bundleId": .string("test.two"), "candidateId": .string("two")], source: .ui, context: context)
    let after = await port.launchCount
    let denyRunner = ToolRunner(registry: .builtins, approver: TargetDeny(), audit: TargetAudit())
    let choiceArgs: [String: ToolValue] = ["name": .string("Telegram"), "path": .string(first.address), "bundleId": .string("test.one"), "candidateId": .string("one")]
    var deniedModel = false
    do { _ = try await denyRunner.invoke(name: "open_app_choice", arguments: choiceArgs, source: .llm, context: context) } catch ToolRunnerError.unrequestedEffect { deniedModel = true } catch {}
    let explicitChoice = try? await denyRunner.invoke(name: "open_app_choice", arguments: choiceArgs, source: .userSelection, context: context)
    let finalCount = await port.launchCount
    return [("model cannot impersonate explicit user selection", deniedModel && explicitChoice != nil && finalCount == 2),
            ("lookup is read-only and ambiguity requires selection", lookup != nil && ambiguity && before == 0),
            ("stale application choice cannot launch", staleRejected && afterStale == 0),
            ("selected application launches once with honest status", after == 1 && chosen == .object(["status": .string("launched"), "name": .string("Telegram"), "pid": .integer(123)]))]
}
