import Foundation
import RebeccAICore

func readToolsChecks() async -> [(String, Bool)] {
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/read-check-\(UUID().uuidString)")
    let fm = FileManager.default
    do {
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let empty = try await ToolRunner(registry: .builtins, approver: ReadToolsApprover(), audit: ReadToolsAudit()).invoke(name: "list_directory", arguments: ["path": .string(base.path)], source: .llm, context: ToolContext())
        let emptyOK: Bool
        if case let .object(obj) = empty, case let .array(items)? = obj["entries"] { emptyOK = items.isEmpty } else { emptyOK = false }
        let path = base.appendingPathComponent("тест файл.md")
        let input = String(repeating: "Привет! ", count: 2000)
        try input.write(to: path, atomically: true, encoding: .utf8)
        let runner = ToolRunner(registry: .builtins, approver: ReadToolsApprover(), audit: ReadToolsAudit())
        let first = try await runner.invoke(name: "read_text", arguments: ["path": .string(path.path)], source: .llm, context: ToolContext())
        guard case let .object(data) = first, case let .integer(offset)? = data["nextOffset"], case let .string(part)? = data["text"] else { return [("read UTF-8 paginated file", false)] }
        let second = try await runner.invoke(name: "read_text", arguments: ["path": .string(path.path), "offset": .integer(offset)], source: .llm, context: ToolContext())
        guard case let .object(next) = second, case let .string(rest)? = next["text"] else { return [("read next page", false)] }
        let listing = try await runner.invoke(name: "list_directory", arguments: ["path": .string(base.path)], source: .llm, context: ToolContext())
        guard case let .object(list) = listing, case let .array(entries)? = list["entries"] else { return [("list directory", false)] }
        let binary = base.appendingPathComponent("binary")
        try Data([0, 1, 2]).write(to: binary)
        var binaryRejected = false, missingRejected = false, badOffsetRejected = false
        do { _ = try await runner.invoke(name: "read_text", arguments: ["path": .string(binary.path)], source: .llm, context: ToolContext()) } catch { binaryRejected = true }
        do { _ = try await runner.invoke(name: "read_text", arguments: ["path": .string(base.appendingPathComponent("missing").path)], source: .llm, context: ToolContext()) } catch { missingRejected = true }
        do { _ = try await runner.invoke(name: "read_text", arguments: ["path": .string(path.path), "offset": .integer(1)], source: .llm, context: ToolContext()) } catch { badOffsetRejected = true }
        let oversized = base.appendingPathComponent("large.txt")
        try Data(repeating: 65, count: 1_048_577).write(to: oversized)
        var largeRejected = false, missingDirectoryRejected = false
        do { _ = try await runner.invoke(name: "read_text", arguments: ["path": .string(oversized.path)], source: .llm, context: ToolContext()) } catch { largeRejected = true }
        do { _ = try await runner.invoke(name: "list_directory", arguments: ["path": .string(base.appendingPathComponent("missing").path)], source: .llm, context: ToolContext()) } catch { missingDirectoryRejected = true }
        let protected = base.appendingPathComponent("protected.txt")
        try "secret".write(to: protected, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: protected.path)
        var denied = false
        do { _ = try await runner.invoke(name: "read_text", arguments: ["path": .string(protected.path)], source: .llm, context: ToolContext()) } catch { denied = true }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: protected.path)
        return [("read reports permission denied", denied), ("empty and missing directories", emptyOK && missingDirectoryRejected), ("large file rejected", largeRejected), ("read UTF-8 pages and stable version", input.hasPrefix(part + rest) && data["version"] == next["version"]), ("list Unicode filenames", entries.contains { if case let .object(item) = $0 { return item["name"] == .string("тест файл.md") }; return false }), ("read rejects binary, missing files and invalid UTF-8 offsets", binaryRejected && missingRejected && badOffsetRejected)]
    } catch { print("Read tools fixture error: \(error)"); return [("read tools fixture", false)] }
}
private struct ReadToolsApprover: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { true } }
private struct ReadToolsAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
