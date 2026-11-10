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
        let context = ToolContext(desktopLinks: link, obsidian: settings, vaultBoundary: boundary, writeScope: WriteScope(filePaths: [path])).authorizingUserRequest("Измени daily и открой daily")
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

private actor DailyCallModel: OllamaChatting {
    var requests = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        if requests == 1 {
            return OllamaMessage(role: "assistant", content: "",
                                 toolCalls: [.init(function: .init(name: "daily_note",
                                                                  arguments: ["text": .string(""), "open": .boolean(false)]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово")
    }
}

private actor DailyReadModel: OllamaChatting {
    let path: String
    var seenExternal = false
    var requests = 0
    init(path: String) { self.path = path }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        if requests == 1 {
            return OllamaMessage(role: "assistant", content: "",
                                 toolCalls: [.init(function: .init(name: "read_text", arguments: ["path": .string(path)]))])
        }
        seenExternal = messages.contains { $0.role == "tool" && $0.content.contains("external") }
        return OllamaMessage(role: "assistant", content: seenExternal ? "Прочитала" : "Не прочитала")
    }
}

private struct DailySearch: FileSearchPort {
    let paths: [String]
    func findFiles(query: String, limit: Int) async throws -> FileSearchResult {
        FileSearchResult(paths: Array(paths.prefix(limit)), truncated: false)
    }
}

func dailyBoundaryChecks() async -> [(String, Bool)] {
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/daily-boundary-\(UUID().uuidString)")
    let vault = base.appendingPathComponent("vault"), outside = base.appendingPathComponent("outside")
    defer { try? FileManager.default.removeItem(at: base) }
    do {
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        var settings = ObsidianSettings(); settings.vaultPath = vault.path; settings.vaultName = "Test"
        settings.dailyFolder = "notes/daily"
        let runner = ToolRunner(registry: .builtins, approver: DailyDeny(), audit: DailyAudit())
        let first = try? await ToolLoop(model: DailyCallModel(), runner: runner).run(
            text: "Создай сегодняшнюю заметку", history: ConversationHistory(), settings: ModelSettings(),
            context: ToolContext(obsidian: settings))
        let relative = try DailyTarget.relativePath(settings: settings)
        let path = try DailyTarget.absolutePath(relative: relative, settings: settings)
        let folderCreated = FileManager.default.fileExists(atPath: vault.appendingPathComponent("notes/daily").path)
        let firstContents = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "missing"
        let second = try? await ToolLoop(model: DailyCallModel(), runner: runner).run(
            text: "Создай сегодняшнюю заметку", history: ConversationHistory(), settings: ModelSettings(),
            context: ToolContext(obsidian: settings))
        let existing = second?.reply.contains("уже существует") == true &&
            (try? String(contentsOfFile: path, encoding: .utf8)) == firstContents
        let missingFolderCreated = first?.reply.contains("Создана daily-заметка") == true && folderCreated

        let external = outside.appendingPathComponent("external.txt")
        try "external".write(to: external, atomically: true, encoding: .utf8)
        let readModel = DailyReadModel(path: external.path)
        let readResult = try? await ToolLoop(model: readModel, runner: runner).run(
            text: "Прочитай daily и внешний файл", history: ConversationHistory(), settings: ModelSettings(),
            context: ToolContext(obsidian: settings))
        let seenExternal = await readModel.seenExternal
        let externalRead = readResult?.reply == "Прочитала" && seenExternal

        let boundary = try FileTarget.resolve(vault.path, allowDirectory: true)
        var listRejected = false
        do { _ = try await runner.invoke(name: "list_directory", arguments: ["path": .string(outside.path)],
                                         source: .llm, context: ToolContext(vaultBoundary: boundary)) }
        catch ObsidianError.outsideVault { listRejected = true } catch {}

        let search = DailySearch(paths: [path, external.path])
        let found = try? await runner.invoke(name: "find_files", arguments: ["query": .string("txt")],
                                             source: .llm, context: ToolContext(files: search, vaultBoundary: boundary))
        let foundPaths: [String]
        if case let .object(fields)? = found, case let .array(items)? = fields["paths"] {
            foundPaths = items.compactMap { item in if case let .string(value) = item { return value }; return nil }
        } else { foundPaths = [] }
        let searchFiltered = foundPaths == [path]

        let outsideTarget = outside.appendingPathComponent("legacy.txt")
        var legacyRejected = false
        do { _ = try await runner.invoke(name: "write_txt", arguments: ["path": .string(outsideTarget.path), "text": .string("bad")],
                                         source: .llm, context: ToolContext(vaultBoundary: boundary,
                                                                            writeScope: WriteScope(filePaths: [outsideTarget.path])).authorizingUserRequest("Запиши в \(outsideTarget.path)")) }
        catch ObsidianError.outsideVault { legacyRejected = true } catch {}
        let legacyUnchanged = !FileManager.default.fileExists(atPath: outsideTarget.path)

        let insideTarget = vault.appendingPathComponent("legacy.txt")
        let insideWritten = (try? await runner.invoke(name: "write_txt", arguments: ["path": .string(insideTarget.path), "text": .string("ok")],
                                                      source: .llm, context: ToolContext(vaultBoundary: boundary,
                                                                                         writeScope: WriteScope(filePaths: [insideTarget.path])).authorizingUserRequest("Запиши в \(insideTarget.path)"))) != nil
        return [
            ("new nested daily folder is created before writing", missingFolderCreated && firstContents == ""),
            ("existing daily folder and note are not overwritten", existing),
            ("daily mention does not block an explicit external read", externalRead),
            ("list and search honor an explicit vault boundary", listRejected && searchFiltered),
            ("legacy write_txt honors vault boundary and still writes inside", legacyRejected && legacyUnchanged && insideWritten),
        ]
    } catch { return [("daily boundary fixture: \(error)", false)] }
}
