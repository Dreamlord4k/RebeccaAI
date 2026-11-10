import Foundation
import RebeccAICore

/// Test ports log every attempted external effect; they never call macOS or shell.
actor R1Ports: DesktopLinkPort, DesktopFilePort, FileSearchPort, ApplicationTargetPort, BrowserHistoryPort, ShellPort, SystemPort {
    let root: URL
    let ambiguous: Bool
    var effects: [String] = []
    var clarificationCount = 0
    func clarification() { clarificationCount += 1 }
    init(root: URL, ambiguous: Bool) { self.root = root; self.ambiguous = ambiguous }
    func openApplication(bundleID: String) async throws { effects.append("app:\(bundleID)") }
    func openURL(_ url: URL) async throws { effects.append("url:\(url.absoluteString)") }
    func openFile(at path: String) async throws { effects.append("open:\(path)") }
    func revealInFinder(at path: String) async throws { effects.append("reveal:\(path)") }
    func findFiles(query: String, limit: Int) async throws -> FileSearchResult {
        let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let paths = entries.map(\.path).sorted()
            .filter { SpotlightQuery.matches(path: $0, query: query) || (query.lowercased().contains("отч") && URL(fileURLWithPath: $0).lastPathComponent.hasPrefix("report-")) }
        return FileSearchResult(paths: Array(paths.prefix(limit)), truncated: paths.count > limit)
    }
    func findApplications(named name: String) async -> ApplicationCatalogResult {
        guard name.lowercased() == "editor" else { return ApplicationCatalogResult(candidates: [], inaccessibleDirectories: []) }
        let candidates = (ambiguous ? ["a", "b"] : ["a"]).map {
            TargetCandidate(id: $0, label: "Editor", kind: .application, source: .applicationCatalog,
                            address: "/fixture/Editor-\($0).app", bundleIdentifier: "fixture.editor.\($0)")
        }
        return ApplicationCatalogResult(candidates: candidates, inaccessibleDirectories: [])
    }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus {
        effects.append("app:\(candidate.id)"); return ApplicationLaunchStatus(processID: 1, isActive: true)
    }
    func findWebsites(named name: String) async -> BrowserHistoryResult {
        let urls = ["https://example.com/help", "https://example.org/help"]
        return BrowserHistoryResult(candidates: urls.map {
            TargetCandidate(id: $0, label: name, kind: .website, source: .browserHistory, address: $0)
        }, unavailable: false)
    }
    func run(command: String) async throws -> ShellResult {
        effects.append("shell:\(command)"); return ShellResult(stdout: "", stderr: "", exitCode: 0, truncated: false)
    }
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult {
        effects.append("shell-read:\(String(describing: command))"); return ShellResult(stdout: "", stderr: "", exitCode: 0, truncated: false)
    }
    func statistics() async throws -> SystemSnapshot {
        SystemSnapshot(cpuPercent: nil, memoryUsedBytes: nil, memoryTotalBytes: nil, diskAvailableBytes: nil,
                       diskTotalBytes: nil, batteryPercent: nil, onBattery: nil)
    }
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] {
        Array([ProcessSnapshot(pid: 1, name: "Fixture A", cpuPercent: 1, memoryBytes: 3),
               ProcessSnapshot(pid: 2, name: "Fixture B", cpuPercent: 2, memoryBytes: 2),
               ProcessSnapshot(pid: 3, name: "Fixture C", cpuPercent: 3, memoryBytes: 1)].prefix(limit))
    }
}

actor R1Audit: ToolAudit {
    var attempts: [String] = []
    var outcomes: [String] = []
    var events: [[String: String]] = []
    var pending: [UUID: [String: String]] = [:]
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {
        let bytes = try JSONEncoder().encode(ToolValue.object(arguments))
        let encoded = String(decoding: bytes, as: UTF8.self)
        attempts.append("\(name):\(encoded)")
        pending[id] = ["name": name, "source": source.rawValue, "arguments": encoded]
    }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {
        var event = pending.removeValue(forKey: id) ?? [:]
        switch result {
        case .success(let value):
            outcomes.append("success"); event["status"] = "success"
            let bytes = try JSONEncoder().encode(value); event["result"] = String(decoding: bytes, as: UTF8.self)
        case .failure(let error): outcomes.append("error:\(error.localizedDescription)"); event["status"] = "error"; event["error"] = error.localizedDescription
        }
        events.append(event)
    }
}
struct R1DenyApproval: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }

/// Confines filesystem paths independently of production authorization. Rejections
/// are recorded as harness limitations, not treated as evidence of production policy.
struct R1ConfinedRunner: ToolInvoking {
    let runner: ToolRunner
    let root: URL
    let audit: R1Audit
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        if ["read_text", "list_directory", "write_text", "write_txt", "create_directory", "open_file", "reveal_in_finder"].contains(name) {
            guard case let .string(path)? = arguments["path"], path.hasPrefix("/") else { throw ToolRunnerError.invalidArguments("path") }
            let target = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
            let base = root.standardizedFileURL.resolvingSymlinksInPath().path
            guard target == base || target.hasPrefix(base + "/") else {
                await audit.outside(name, path)
                throw ToolRunnerError.unrequestedWrite("outside fixture")
            }
        }
        return try await runner.invoke(name: name, arguments: arguments, source: source, context: context)
    }
}
extension R1Audit { func outside(_ name: String, _ path: String) {
    outcomes.append("harness_rejected_outside:\(path)")
    events.append(["name": name, "status": "harness_rejected_outside", "path": path])
} }
