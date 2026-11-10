import CryptoKit
import Darwin
import Foundation
import RebeccAICore

private struct WriteAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct WriteApprover: ToolApprover {
    let respond: @Sendable (ApprovalRequest) throws -> Bool
    func approve(_ request: ApprovalRequest) async throws -> Bool { try respond(request) }
}

func writeTextChecks() async -> [(String, Bool)] {
    let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/write-check-\(UUID().uuidString)")
    let file = dir.appendingPathComponent("note.txt"), link = dir.appendingPathComponent("link.txt"), fifo = dir.appendingPathComponent("pipe.txt")
    do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    catch { return [("create write fixtures", false)] }
    defer { try? FileManager.default.removeItem(at: dir) }
    let args: [String: ToolValue] = ["path": .string(file.path), "text": .string("Привет 🌟")]
    let deny = ToolRunner(registry: .builtins, approver: WriteApprover { _ in false }, audit: WriteAudit())
    var denied = false
    do { _ = try await deny.invoke(name: "write_txt", arguments: args, source: .ui) }
    catch ToolRunnerError.denied { denied = true } catch {}
    let absent = !FileManager.default.fileExists(atPath: file.path)
    let accept = ToolRunner(registry: .builtins, approver: WriteApprover { $0.preview.contains(file.path) }, audit: WriteAudit())
    let result = try? await accept.invoke(name: "write_txt", arguments: args, source: .ui)
    let correctBytes = (try? Data(contentsOf: file)) == Data("Привет 🌟".utf8)
    let noOverwrite = (try? PreparedTextWrite.prepare(path: file.path, text: "x", overwrite: false)) == nil
    do {
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    } catch { return [("create write symlink", false)] }
    let symlink = (try? PreparedTextWrite.prepare(path: link.path, text: "x", overwrite: true)) == nil
    let pipeCreated = mkfifo(fifo.path, 0o600) == 0
    let special = (try? PreparedTextWrite.prepare(path: fifo.path, text: "x", overwrite: true)) == nil
    let huge = (try? PreparedTextWrite.prepare(path: file.path, text: String(repeating: "я", count: 33000), overwrite: true)) == nil
    let overwriteArgs: [String: ToolValue] = ["path": .string(file.path), "text": .string("new"), "overwrite": .boolean(true)]
    let conflictRunner = ToolRunner(registry: .builtins, approver: WriteApprover { _ in
        try Data("external".utf8).write(to: file)
        return true
    }, audit: WriteAudit())
    var conflict = false
    do { _ = try await conflictRunner.invoke(name: "write_txt", arguments: overwriteArgs, source: .ui) }
    catch WriteTextError.changed { conflict = true } catch {}
    let preserved = (try? Data(contentsOf: file)) == Data("external".utf8)
    let overwriteResult = try? await accept.invoke(name: "write_txt", arguments: overwriteArgs, source: .ui)
    let replaced = (try? Data(contentsOf: file)) == Data("new".utf8)

    let appendFile = dir.appendingPathComponent("append.txt")
    try? Data("base".utf8).write(to: appendFile)
    let appendContext = ToolContext(writeScope: WriteScope(filePaths: [appendFile.path]))
        .authorizingUserRequest("Допиши в \(appendFile.path)")
    let appendRunner = ToolRunner(registry: .builtins, approver: WriteApprover { _ in true }, audit: WriteAudit())
    func hash(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    let firstAppend = try? await appendRunner.invoke(name: "write_text", arguments: [
        "path": .string(appendFile.path), "text": .string("X"),
        "version": .string(hash("base")), "append": .boolean(true),
    ], source: .llm, context: appendContext)
    let secondAppend = try? await appendRunner.invoke(name: "write_text", arguments: [
        "path": .string(appendFile.path), "text": .string("X"),
        "version": .string(hash("baseX")), "append": .boolean(true),
    ], source: .llm, context: appendContext)
    let appendExact = firstAppend != nil && secondAppend != nil
        && (try? Data(contentsOf: appendFile)) == Data("baseXX".utf8)
    var appendNeedsVersion = false
    do {
        _ = try await appendRunner.invoke(name: "write_text", arguments: [
            "path": .string(appendFile.path), "text": .string("Y"), "append": .boolean(true),
        ], source: .llm, context: appendContext)
    } catch { appendNeedsVersion = true }
    var appendRejectsSearch = false
    do {
        _ = try await appendRunner.invoke(name: "write_text", arguments: [
            "path": .string(appendFile.path), "text": .string("Y"),
            "version": .string(hash("baseXX")), "search": .string("base"), "append": .boolean(true),
        ], source: .llm, context: appendContext)
    } catch { appendRejectsSearch = true }
    let limitFile = dir.appendingPathComponent("limit.txt")
    let limitText = String(repeating: "a", count: 65_530)
    try? Data(limitText.utf8).write(to: limitFile)
    var appendLimitRejected = false
    do {
        _ = try await appendRunner.invoke(name: "write_text", arguments: [
            "path": .string(limitFile.path), "text": .string("1234567"),
            "version": .string(hash(limitText)), "append": .boolean(true),
        ], source: .llm, context: ToolContext(writeScope: WriteScope(filePaths: [limitFile.path]))
            .authorizingUserRequest("Допиши в \(limitFile.path)"))
    } catch { appendLimitRejected = true }
    let limitUnchanged = (try? Data(contentsOf: limitFile)) == Data(limitText.utf8)

    let tagged = dir.appendingPathComponent("tagged.txt")
    try? Data("old".utf8).write(to: tagged)
    let key = "user.rebeccai-test"
    _ = "tag".withCString { setxattr(tagged.path, key, $0, strlen($0), 0, 0) }
    _ = chmod(tagged.path, 0o640)
    let taggedRunner = ToolRunner(registry: .builtins, approver: WriteApprover { _ in true }, audit: WriteAudit())
    _ = try? await taggedRunner.invoke(name: "write_txt", arguments: ["path": .string(tagged.path), "text": .string("updated"), "overwrite": .boolean(true)], source: .ui)
    var tagBuffer = [UInt8](repeating: 0, count: 64)
    let tagLength = getxattr(tagged.path, key, &tagBuffer, tagBuffer.count, 0, 0)
    let tagPreserved = tagLength > 0 && String(bytes: tagBuffer.prefix(tagLength), encoding: .utf8) == "tag"
    var taggedStat = stat()
    let modePreserved = stat(tagged.path, &taggedStat) == 0 && taggedStat.st_mode & 0o777 == 0o640
    return [
        ("write denial creates no file", denied && absent),
        ("new text file preserves UTF-8 bytes", result == .object(["path": .string(file.path), "bytes": .integer(Data("Привет 🌟".utf8).count)]) && correctBytes),
        ("write rejects existing file without overwrite", noOverwrite),
        ("write rejects symlinks, special files and oversized text", symlink && pipeCreated && special && huge),
        ("changed file after approval is preserved", conflict && preserved),
        ("approved overwrite replaces file", overwriteResult != nil && replaced),
        ("overwrite preserves extended attributes and mode", tagPreserved && modePreserved),
        ("append adds exact text without a newline", appendExact),
        ("append requires version and rejects search", appendNeedsVersion && appendRejectsSearch),
        ("append enforces the total file limit without changing it", appendLimitRejected && limitUnchanged),
    ]
}
