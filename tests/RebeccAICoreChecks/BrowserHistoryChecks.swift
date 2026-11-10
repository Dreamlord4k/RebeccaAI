import Foundation
import SQLite3
import RebeccAICore

private actor HistoryProbe: BrowserHistoryPort {
    var calls = 0
    func findWebsites(named name: String) async -> BrowserHistoryResult {
        calls += 1
        func candidate(_ address: String) -> TargetCandidate {
            TargetCandidate(id: address, label: "курс", kind: .website, source: .browserHistory, address: address)
        }
        return BrowserHistoryResult(candidates: [candidate("https://example.com/one"), candidate("https://example.org/two"), candidate("https://example.com/?token=secret")], unavailable: false)
    }
}
private struct EmptyHistoryApps: ApplicationTargetPort {
    func findApplications(named name: String) async -> ApplicationCatalogResult { ApplicationCatalogResult(candidates: [], inaccessibleDirectories: []) }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus { throw DesktopLinkError.unavailable }
}
private struct HistoryModel: OllamaChatting {
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage { OllamaMessage(role: "assistant", content: "Не найдено") }
}
private actor HistoryLinks: DesktopLinkPort {
    var addresses: [String] = []
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws { addresses.append(url.absoluteString) }
}
private struct HistoryAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct HistoryDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
func browserHistoryChecks() async -> [(String, Bool)] {
    let probe = HistoryProbe()
    let disabled = await WebsiteResolver.clarification(name: "курс", history: nil)
    let before = await probe.calls
    let choice = await WebsiteResolver.clarification(name: "курс", history: probe)
    let calls = await probe.calls
    let settings = Settings()
    let links = HistoryLinks()
    let runner = ToolRunner(registry: .builtins, approver: HistoryDeny(), audit: HistoryAudit())
    var routedChoice: WebsiteChoiceRequired?
    do { _ = try await ToolLoop(model: HistoryModel(), runner: runner).run(text: "Открой курс", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(desktopLinks: links, applicationTargets: EmptyHistoryApps(), browserHistory: probe)) }
    catch let value as WebsiteChoiceRequired { routedChoice = value } catch {}
    let beforeSelection = await links.addresses
    var remembered = Settings()
    if let second = routedChoice?.candidates.last {
        _ = try? await runner.invoke(name: "open_url", arguments: ["url": .string(second.address)], source: .historySelection, context: ToolContext(desktopLinks: links))
    }
    let afterSelection = await links.addresses
    let selectedSecond = routedChoice?.candidates.count == 2 && beforeSelection.isEmpty && afterSelection == ["https://example.org/two"] && WebsiteResolver.resolve("курс", aliases: remembered.effectiveSiteAliases) == .needsClarification
    if let second = routedChoice?.candidates.last { try? remembered.setSiteAlias(name: "курс", url: second.address) }
    let searchesBeforeRepeat = await probe.calls
    _ = try? await runner.invoke(name: "open_site", arguments: ["name": .string("курс")], source: .llm, context: ToolContext(desktopLinks: links, siteAliases: remembered.effectiveSiteAliases, browserHistory: probe).authorizingUserRequest("Открой курс"))
    let searchesAfterRepeat = await probe.calls, afterRepeat = await links.addresses
    let rememberedRepeat = selectedSecond && WebsiteResolver.resolve("курс", aliases: remembered.effectiveSiteAliases) == .resolved(URL(string: "https://example.org/two")!) && searchesBeforeRepeat == searchesAfterRepeat && afterRepeat == ["https://example.org/two", "https://example.org/two"]
    let sequenceLinks = HistoryLinks(), sequenceHistory = HistoryProbe()
    var sequenceChoice: WebsiteChoiceRequired?
    do { _ = try await ToolLoop(model: HistoryModel(), runner: runner).run(text: "Запомни выбор, затем снова открой курс", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(desktopLinks: sequenceLinks, applicationTargets: EmptyHistoryApps(), browserHistory: sequenceHistory)) }
    catch let value as WebsiteChoiceRequired { sequenceChoice = value } catch {}
    let beforeExplicitChoice = await sequenceLinks.addresses
    var sequenceSettings = Settings()
    if let second = sequenceChoice?.candidates.last {
        try? sequenceSettings.setSiteAlias(name: "курс", url: second.address)
        _ = try? await runner.invoke(name: "open_url", arguments: ["url": .string(second.address)], source: .historySelection, context: ToolContext(desktopLinks: sequenceLinks))
    }
    let searchCount = await sequenceHistory.calls
    let repeated = try? await ToolLoop(model: HistoryModel(), runner: runner).run(text: "Открой курс", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(desktopLinks: sequenceLinks, siteAliases: sequenceSettings.effectiveSiteAliases, applicationTargets: EmptyHistoryApps(), browserHistory: sequenceHistory))
    let sequenceAddresses = await sequenceLinks.addresses, finalSearchCount = await sequenceHistory.calls
    let safeSequence = sequenceChoice?.candidates.count == 2 && beforeExplicitChoice.isEmpty && sequenceAddresses == ["https://example.org/two", "https://example.org/two"] && searchCount == finalSearchCount && repeated?.reply.contains("передана браузеру") == true
    let home = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/browser-history-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    var synthetic = false
    do {
        func database(_ relative: String, sql: String) throws {
            let file = home.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            var db: OpaquePointer?
            guard sqlite3_open(file.path, &db) == SQLITE_OK, let db else { throw CocoaError(.fileWriteUnknown) }
            defer { sqlite3_close(db) }
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
        }
        try database("Library/Application Support/Google/Chrome/Default/History", sql: "CREATE TABLE urls(url TEXT,title TEXT,last_visit_time INTEGER); INSERT INTO urls VALUES('https://example.com/course','Курс Chrome',1),('https://example.com/?token=secret','Курс',2)")
        try database("Library/Application Support/Firefox/Profiles/test/places.sqlite", sql: "CREATE TABLE moz_places(url TEXT,title TEXT,last_visit_date INTEGER); INSERT INTO moz_places VALUES('https://example.org/course','Курс Firefox',1)")
        try database("Library/Safari/History.db", sql: "CREATE TABLE history_items(id INTEGER,url TEXT); CREATE TABLE history_visits(history_item INTEGER,title TEXT,visit_time INTEGER); INSERT INTO history_items VALUES(1,'https://example.net/course'); INSERT INTO history_visits VALUES(1,'Курс Safari',1)")
        let actual = await BrowserHistoryReader(homeDirectory: home).findWebsites(named: "курс")
        synthetic = !actual.unavailable && actual.candidates.count == 3 && actual.candidates.allSatisfy { !$0.address.contains("token") }
    } catch {}
    return [
        ("browser history is disabled by default", settings.browserHistoryEnabled != true && disabled.candidates.isEmpty && before == 0),
        ("browser history yields two candidates without token URLs", calls == 1 && choice.candidates.count == 2 && choice.candidates.allSatisfy { !$0.address.contains("token") }),
        ("browser history choices omit candidates from logs", !String(describing: choice).contains("example")),
        ("browser history waits for selection and remembers only selected site", selectedSecond),
        ("remembered history selection opens again without another search", rememberedRepeat),
        ("remember choice sequence requests selection and reopens saved alias", safeSequence),
        ("remember choice parser does not skip an earlier file action", CommandVerb.openingSubjectAfterRememberChoice("Прочитай файл и открой курс") == nil),
        ("browser history searches synthetic Chrome Firefox and Safari databases", synthetic),
    ]
}
