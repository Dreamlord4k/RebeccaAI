import Foundation
import RebeccAICore

private actor ObsidianProbe: DesktopLinkPort {
    var calls: [String] = []
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws { calls.append(url.absoluteString) }
}
private struct ObsidianAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct ObsidianApprover: ToolApprover {
    let inspect: @Sendable (ApprovalRequest) throws -> Bool
    func approve(_ request: ApprovalRequest) async throws -> Bool { try inspect(request) }
}

func obsidianChecks() async -> [(String, Bool)] {
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/obsidian-check-\(UUID().uuidString)")
    let vault = base.appendingPathComponent("vault")
    let note = vault.appendingPathComponent("Заметка & тест.md")
    let outside = base.appendingPathComponent("outside.md")
    let escape = vault.appendingPathComponent("escape.md")
    let manager = FileManager.default
    do {
        try manager.createDirectory(at: vault, withIntermediateDirectories: true)
        try Data("note".utf8).write(to: note)
        try Data("outside".utf8).write(to: outside)
        try manager.createSymbolicLink(at: escape, withDestinationURL: outside)
    } catch { return [("create Obsidian fixtures", false)] }
    defer { try? manager.removeItem(at: base) }
    let probe = ObsidianProbe()
    var settings = ObsidianSettings(); settings.vaultPath = vault.path; settings.vaultName = "Мой vault &"
    let context = ToolContext(desktopLinks: probe, obsidian: settings)
    let traversal = (try? ObsidianAction.prepare(file: "../outside.md", context: context)) == nil
    let absolute = (try? ObsidianAction.prepare(file: outside.path, context: context)) == nil
    let escaped = (try? ObsidianAction.prepare(file: "escape.md", context: context)) == nil
    let unconfigured = (try? ObsidianAction.prepare(file: note.lastPathComponent, context: ToolContext())) == nil
    let expected = "obsidian://open?vault=%D0%9C%D0%BE%D0%B9%20vault%20%26&file=%D0%97%D0%B0%D0%BC%D0%B5%D1%82%D0%BA%D0%B0%20%26%20%D1%82%D0%B5%D1%81%D1%82.md"
    let runner = ToolRunner(registry: .builtins, approver: ObsidianApprover { request in request.preview.contains(expected) && request.preview.contains(note.path) }, audit: ObsidianAudit())
    let args: [String: ToolValue] = ["file": .string(note.lastPathComponent)]
    let result = try? await runner.invoke(name: "obsidian_open", arguments: args, source: .ui, context: context)
    let calls = await probe.calls
    let conflict = ToolRunner(registry: .builtins, approver: ObsidianApprover { _ in
        try FileManager.default.removeItem(at: note)
        try FileManager.default.createSymbolicLink(at: note, withDestinationURL: outside)
        return true
    }, audit: ObsidianAudit())
    var changed = false
    do { _ = try await conflict.invoke(name: "obsidian_open", arguments: args, source: .ui, context: context) }
    catch DesktopFileError.changed { changed = true } catch {}
    let noExtra = await probe.calls == calls
    return [
        ("Obsidian rejects traversal, absolute paths and symlink escape", traversal && absolute && escaped),
        ("Obsidian requires a configured vault", unconfigured),
        ("Obsidian displays and opens encoded vault URL", result == .object(["urlDispatched": .boolean(true), "url": .string(expected), "message": .string("Запрос передан Obsidian; отображение заметки не проверено.")]) && calls == [expected]),
        ("Obsidian rejects changed note after approval", changed && noExtra),
    ]
}
