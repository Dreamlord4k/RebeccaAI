import Foundation
import RebeccAICore

private actor DailyLink: DesktopLinkPort {
    var urls: [String] = []
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws { urls.append(url.absoluteString) }
}
private struct DailyAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct DailyDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }

func dailyIntegrationChecks() async -> [(String, Bool)] {
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/daily-integration-\(UUID().uuidString)")
    let vault = base.appendingPathComponent("vault"), outside = base.appendingPathComponent("outside")
    defer { try? FileManager.default.removeItem(at: base) }
    do {
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        var settings = ObsidianSettings(); settings.vaultPath = vault.path; settings.vaultName = "Test"
        let relative = try DailyTarget.relativePath(settings: settings)
        let path = try DailyTarget.absolutePath(relative: relative, settings: settings)
        try "before".write(toFile: path, atomically: true, encoding: .utf8)
        let link = DailyLink(), boundary = try FileTarget.resolve(vault.path, allowDirectory: true)
        let context = ToolContext(desktopLinks: link, obsidian: settings, vaultBoundary: boundary, writeScope: WriteScope(filePaths: [path]))
        let runner = ToolRunner(registry: .builtins, approver: DailyDeny(), audit: DailyAudit())
        let read = try await runner.invoke(name: "read_text", arguments: ["path": .string(path)], source: .llm, context: context)
        guard case let .object(fields) = read, case let .string(version)? = fields["version"] else { return [("daily read version", false)] }
        let args: [String: ToolValue] = ["path": .string(path), "text": .string("after"), "version": .string(version)]
        let written = try await runner.invoke(name: "write_text", arguments: args, source: .llm, context: context)
        var stale = false
        do { _ = try await runner.invoke(name: "write_text", arguments: args, source: .llm, context: context) } catch { stale = true }
        let reread = try await runner.invoke(name: "read_text", arguments: ["path": .string(path)], source: .llm, context: context)
        _ = try await runner.invoke(name: "obsidian_open", arguments: ["file": .string(relative)], source: .llm, context: context)
        let urls = await link.urls
        let traversal = (try? DailyTarget.absolutePath(relative: "../outside/note.md", settings: settings)) == nil
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("escape"), withDestinationURL: outside)
        let escaped = (try? DailyTarget.absolutePath(relative: "escape/note.md", settings: settings)) == nil
        guard case let .object(after) = reread, case let .string(content)? = after["text"], case let .object(result) = written else { return [("daily verified result", false)] }
        return [("daily existing note checks version and content", stale && content == "after" && result["verified"] == .boolean(true)),
                ("daily rejects traversal and symlink and dispatches URI", traversal && escaped && urls.count == 1 && urls[0].contains(relative))]
    } catch { return [("daily integration fixture: \(error)", false)] }
}
