import Foundation
import RebeccAICore

private actor DesktopProbe: DesktopFilePort {
    var opened: [String] = []
    func openFile(at path: String) async throws { opened.append(path) }
    func revealInFinder(at path: String) async throws { opened.append(path) }
}
private struct FileAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct FileApprover: ToolApprover {
    let answer: Bool
    let beforeAnswer: @Sendable (ApprovalRequest) throws -> Void
    func approve(_ request: ApprovalRequest) async throws -> Bool {
        try beforeAnswer(request)
        return answer
    }
}

func desktopFileChecks() async -> [(String, Bool)] {
    let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/file-check-\(UUID().uuidString)")
    let first = directory.appendingPathComponent("first.txt")
    let second = directory.appendingPathComponent("second.txt")
    let link = directory.appendingPathComponent("link.txt")
    let manager = FileManager.default
    do {
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("one".utf8).write(to: first)
        try Data("two".utf8).write(to: second)
        try manager.createSymbolicLink(at: link, withDestinationURL: first)
    } catch { return [("create desktop file test fixtures", false)] }
    defer { try? manager.removeItem(at: directory) }
    let desktop = DesktopProbe()
    let context = ToolContext(desktopFiles: desktop)
    let registry = ToolRegistry.builtins
    let args: [String: ToolValue] = ["path": .string(link.path)]
    let previewTarget = try? FileTarget.resolve(link.path, allowDirectory: false)
    let invalidRelative = (try? FileTarget.resolve("relative", allowDirectory: false)) == nil
    let rejectedDirectory = (try? FileTarget.resolve(directory.path, allowDirectory: false)) == nil
    let acceptedDirectory = (try? FileTarget.resolve(directory.path, allowDirectory: true)) != nil
    let deny = ToolRunner(registry: registry, approver: FileApprover(answer: false, beforeAnswer: { _ in }), audit: FileAudit())
    var denied = false
    do { _ = try await deny.invoke(name: "open_file", arguments: args, source: .ui, context: context) }
    catch ToolRunnerError.denied { denied = true } catch {}
    let noneAfterDeny = await desktop.opened.isEmpty
    let conflict = ToolRunner(registry: registry, approver: FileApprover(answer: true, beforeAnswer: { request in
        guard request.preview.contains(first.path) else { throw DesktopFileError.invalidPath }
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second)
    }), audit: FileAudit())
    var changed = false
    do { _ = try await conflict.invoke(name: "open_file", arguments: args, source: .ui, context: context) }
    catch DesktopFileError.changed { changed = true } catch {}
    let noneAfterConflict = await desktop.opened.isEmpty
    let accept = ToolRunner(registry: registry, approver: FileApprover(answer: true, beforeAnswer: { _ in }), audit: FileAudit())
    let result = try? await accept.invoke(name: "reveal_in_finder", arguments: args, source: .ui, context: context)
    let opened = await desktop.opened
    let cancel = ToolRunner(registry: registry, approver: FileApprover(answer: true, beforeAnswer: { _ in throw CancellationError() }), audit: FileAudit())
    var cancelled = false
    do { _ = try await cancel.invoke(name: "open_file", arguments: args, source: .ui, context: context) }
    catch is CancellationError { cancelled = true } catch {}
    let noExtraAction = await desktop.opened == opened
    return [
        ("file target resolves symlink for preview", previewTarget?.resolvedPath == first.path),
        ("file target validates absolute paths and types", invalidRelative && rejectedDirectory && acceptedDirectory),
        ("file open denied without desktop action", denied && noneAfterDeny),
        ("file target replacement after approval is rejected", changed && noneAfterConflict),
        ("finder reveal uses approved resolved target", result == .object(["revealed": .boolean(true)]) && opened == [second.path]),
        ("cancelled file approval has no desktop action", cancelled && noExtraAction),
    ]
}
