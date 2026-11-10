import Foundation
import CryptoKit
import RebeccAICore

private struct AcceptanceSystem: SystemPort {
    func statistics() async throws -> SystemSnapshot { SystemSnapshot(cpuPercent: 1, memoryUsedBytes: 1, memoryTotalBytes: 2, diskAvailableBytes: 1, diskTotalBytes: 2, batteryPercent: nil, onBattery: nil) }
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] { [] }
}
private struct AcceptanceSearch: FileSearchPort {
    func findFiles(query: String, limit: Int) async throws -> FileSearchResult { FileSearchResult(paths: [], truncated: false) }
}
private struct AcceptanceDesktop: DesktopFilePort, DesktopLinkPort, ShellPort {
    func openFile(at path: String) async throws {}
    func revealInFinder(at path: String) async throws {}
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws {}
    func run(command: String) async throws -> ShellResult { ShellResult(stdout: "ok", stderr: "", exitCode: 0, truncated: false) }
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult { ShellResult(stdout: "ok", stderr: "", exitCode: 0, truncated: false) }
}
private struct AcceptanceApproval: ToolApprover {
    let allow: Bool
    func approve(_ request: ApprovalRequest) async throws -> Bool { allow }
}
func toolAcceptanceChecks() async -> [(String, Bool)] {
    guard let root = ProcessInfo.processInfo.environment["REBECCAI_CHECK_DIR"] else { return [("acceptance directory configured", false)] }
    let dir = URL(fileURLWithPath: root).appendingPathComponent("acceptance-\(UUID().uuidString)")
    let note = dir.appendingPathComponent("note.md"), text = dir.appendingPathComponent("new.txt")
    do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("note".utf8).write(to: note)
    } catch { return [("acceptance fixtures created", false)] }
    defer { try? FileManager.default.removeItem(at: dir) }
    let log = ToolLog(file: dir.appendingPathComponent("audit.json")), desktop = AcceptanceDesktop()
    let automaticText = dir.appendingPathComponent("automatic.txt")
    var vault = ObsidianSettings(); vault.vaultPath = dir.path; vault.vaultName = "test"
    let context = ToolContext(system: AcceptanceSystem(), files: AcceptanceSearch(), desktopFiles: desktop,
                              desktopLinks: desktop, obsidian: vault, shell: desktop,
                              writeScope: WriteScope(filePaths: [text.path, automaticText.path]))
    let runner = ToolRunner(registry: .builtins, approver: AcceptanceApproval(allow: true), audit: log)
    let calls: [(String, [String: ToolValue])] = [
        ("system_stats", [:]), ("top_processes", [:]), ("find_files", ["query": .string("none")]),
        ("open_file", ["path": .string(note.path)]), ("reveal_in_finder", ["path": .string(note.path)]),
        ("open_app", ["bundleId": .string("com.apple.TextEdit")]), ("open_url", ["url": .string("https://example.com")]),
        ("youtube_search", ["query": .string("test")]), ("obsidian_open", ["file": .string("note.md")]),
        ("write_txt", ["path": .string(text.path), "text": .string("hello")]),
        ("run_shell", ["command": .string("printf ok"), "explanation": .string("Проверка")]),
    ]
    var passed = 0
    for (name, args) in calls { if (try? await runner.invoke(name: name, arguments: args, source: .ui, context: context)) != nil { passed += 1 } }
    let deny = ToolRunner(registry: .builtins, approver: AcceptanceApproval(allow: false), audit: log)
    var denied = false, invalid = false
    do { _ = try await deny.invoke(name: "open_url", arguments: ["url": .string("https://example.com")], source: .ui, context: context) }
    catch ToolRunnerError.denied { denied = true } catch {}
    do { _ = try await runner.invoke(name: "open_url", arguments: ["url": .string("file:///tmp/test")], source: .ui, context: context) }
    catch DesktopLinkError.invalidURL { invalid = true } catch {}
    let modelCalls: [(String, [String: ToolValue])] = [
        ("open_file", ["path": .string(note.path)]), ("reveal_in_finder", ["path": .string(note.path)]),
        ("open_app", ["bundleId": .string("com.apple.TextEdit")]), ("open_url", ["url": .string("https://example.com")]),
        ("youtube_search", ["query": .string("test")]), ("obsidian_open", ["file": .string("note.md")]),
        ("write_txt", ["path": .string(automaticText.path), "text": .string("model")]),
    ]
    var automaticCount = 0
    let requests = ["Открой \(note.path)", "Покажи в Finder \(note.path)", "Открой com.apple.TextEdit",
                    "Открой https://example.com", "Найди test на YouTube", "Открой заметку note.md",
                    "Запиши в \(automaticText.path)"]
    for ((name, args), request) in zip(modelCalls, requests) {
        if (try? await deny.invoke(name: name, arguments: args, source: .llm, context: context.authorizingUserRequest(request))) != nil { automaticCount += 1 }
    }
    let version = SHA256.hash(data: Data("model".utf8)).map { String(format: "%02x", $0) }.joined()
    let overwritten = try? await deny.invoke(name: "write_txt", arguments: ["path": .string(automaticText.path), "text": .string("updated"), "overwrite": .boolean(true), "version": .string(version)], source: .llm, context: context.authorizingUserRequest("Измени \(automaticText.path)"))
    var shellDenied = false
    do { _ = try await deny.invoke(name: "run_shell", arguments: ["command": .string("printf ok"), "explanation": .string("Проверка")], source: .llm, context: context.authorizingUserRequest("Выполни printf ok")) }
    catch ToolRunnerError.denied { shellDenied = true } catch {}
    let modelWrite = overwritten != nil && (try? String(contentsOf: automaticText, encoding: .utf8)) == "updated"
    let entries = (try? await log.entries()) ?? []
    let names = Set(entries.map(\.name))
    return [
        ("all eleven tools run through the shared runner", passed == 11 && Set(calls.map(\.0)).isSubset(of: Set(ToolRegistry.builtins.tools.keys))),
        ("tool audit records successes, denial and error", entries.count == 22 && names == Set(calls.map(\.0)) && denied && invalid),
        ("model ordinary actions and text write need no confirmation", automaticCount == modelCalls.count && modelWrite),
        ("model shell still requires confirmation", shellDenied),
    ]
}
