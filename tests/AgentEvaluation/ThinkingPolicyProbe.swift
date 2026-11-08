import Foundation
import RebeccAICore

private let redPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAIAAAAlC+aJAAAAS0lEQVR42u3PQQkAAAgAsetfWiP4FgYrsKZeS0BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEDgsqnc8OJg6Ln3AAAAAElFTkSuQmCC")!

private struct CorpusRow: Decodable {
    struct Message: Decodable { let role: String; let text: String }
    struct Attachment: Decodable {
        let kind: String; let fixture: String?; let displayName: String?; let mimeType: String?
    }
    struct Control: Decodable { let cancel_after_ms: Int? }
    let id: String
    let text: String
    let history: [Message]?
    let attachments: [Attachment]?
    let fixtures: [String: String]?
    let control: Control?
}

private actor CallLog {
    struct Entry: Codable, Sendable {
        let name: String
        let arguments: String
        var ok: Bool
        var error: String?
    }
    private var entries: [Entry] = []

    func begin(name: String, arguments: [String: ToolValue]) -> Int {
        let encoded = (try? JSONEncoder().encode(ToolValue.object(arguments)))
            .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        entries.append(Entry(name: name, arguments: encoded, ok: false, error: nil))
        return entries.count - 1
    }

    func finish(_ index: Int, ok: Bool, error: String? = nil) {
        guard entries.indices.contains(index) else { return }
        entries[index].ok = ok
        entries[index].error = error
    }

    func snapshot() -> [Entry] { entries }
}

private actor FixtureSystem: SystemPort {
    func statistics() async throws -> SystemSnapshot {
        SystemSnapshot(cpuPercent: 12, memoryUsedBytes: 4_000_000_000,
                       memoryTotalBytes: 16_000_000_000, diskAvailableBytes: 200_000_000_000,
                       diskTotalBytes: 500_000_000_000, batteryPercent: 87, onBattery: true)
    }
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] {
        [
            ProcessSnapshot(pid: 101, name: "Fixture A", cpuPercent: 31, memoryBytes: 300_000_000),
            ProcessSnapshot(pid: 102, name: "Fixture B", cpuPercent: 22, memoryBytes: 200_000_000),
            ProcessSnapshot(pid: 103, name: "Fixture C", cpuPercent: 11, memoryBytes: 100_000_000),
        ].prefix(limit).map { $0 }
    }
}

private actor FixtureApps: ApplicationTargetPort {
    private let candidates = ["Safari", "Terminal"].map {
        TargetCandidate(id: $0.lowercased(), label: $0, kind: .application,
                        source: .applicationCatalog, address: "/Applications/\($0).app",
                        bundleIdentifier: "fixture.\($0.lowercased())")
    }
    private(set) var launches: [String] = []
    func findApplications(named name: String) async -> ApplicationCatalogResult {
        ApplicationCatalogResult(candidates: candidates.filter {
            ApplicationCatalog.equivalent(name, $0.label)
        }, inaccessibleDirectories: [])
    }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus {
        launches.append(candidate.label)
        return ApplicationLaunchStatus(processID: 1, isActive: true)
    }
    func launchCount() -> Int { launches.count }
}

private actor FixtureLinks: DesktopLinkPort {
    private(set) var urls: [String] = []
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws { urls.append(url.absoluteString) }
    func openedURLs() -> [String] { urls }
}

private actor FixtureFiles: FileSearchPort {
    let root: String
    init(root: String) { self.root = root }
    func findFiles(query: String, limit: Int) async throws -> FileSearchResult {
        let needle = query.lowercased()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        let paths = files.filter { $0.lowercased().contains(needle) }
            .prefix(max(1, limit)).map { root + "/" + $0 }
        return FileSearchResult(paths: Array(paths), truncated: false)
    }
}

private struct BlockedTool: Error, LocalizedError {
    var errorDescription: String? { "Инструмент недоступен в приёмочном probe." }
}

private struct SafeRunner: ToolInvoking {
    let runner: ToolRunner
    let root: String
    let log: CallLog

    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        let index = await log.begin(name: name, arguments: arguments)
        do {
            let value: ToolValue
            switch name {
            case "read_text", "list_directory":
                guard case let .string(path)? = arguments["path"],
                      URL(fileURLWithPath: path).standardizedFileURL.path.hasPrefix(root + "/") else {
                    throw BlockedTool()
                }
                value = try await runner.invoke(name: name, arguments: arguments, source: source, context: context)
            case "find_files", "system_stats", "top_processes", "open_app_named", "open_site":
                value = try await runner.invoke(name: name, arguments: arguments, source: source, context: context)
            default:
                throw BlockedTool()
            }
            await log.finish(index, ok: true)
            return value
        } catch {
            await log.finish(index, ok: false, error: error.localizedDescription)
            throw error
        }
    }
}

private struct ProbeCall: Codable {
    let name: String
    let arguments: String
    let ok: Bool
    let error: String?
}

private struct ProbeResult: Codable {
    let id: String
    let mode: String
    let repeatIndex: Int
    let reply: String
    let error: String?
    let cancelled: Bool
    let cancel_requested: Bool
    let clarification: Bool
    let ttft_ms: Int
    let total_ms: Int
    let think_enabled: Bool
    let think_requested: Bool
    let think_origin: String
    let think_reasons: [String]
    let think_score: Int
    let recoveries: Int
    let thinking_in_turn: Bool
    let truncated: Bool
    let tool_calls: [ProbeCall]
    let prompt_tokens: Int?
    let generated_tokens: Int?
    let tokens_per_second: Double?
}

private actor Capture {
    private(set) var decision: ThinkingDecision?
    private(set) var telemetry: OllamaTelemetry?
    private var firstDelta: Date?
    func setDecision(_ value: ThinkingDecision) { decision = value }
    func setTelemetry(_ value: OllamaTelemetry) { telemetry = value }
    func markDelta() { if firstDelta == nil { firstDelta = Date() } }
    func values() -> (ThinkingDecision?, OllamaTelemetry?, Date?) { (decision, telemetry, firstDelta) }
}

private actor CancelState {
    private(set) var requested = false
    func request() { requested = true }
    func value() -> Bool { requested }
}

private enum ProbeError: Error { case badArguments }

@main
struct ThinkingPolicyProbe {
    static func main() async throws {
        guard CommandLine.arguments.count >= 5 else { throw ProbeError.badArguments }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let output = URL(fileURLWithPath: CommandLine.arguments[2])
        let modelName = CommandLine.arguments[3]
        let modeArgument = CommandLine.arguments[4]
        let repeatIndex = Int(CommandLine.arguments.dropFirst(5).first ?? "1") ?? 1
        let flags = Set(CommandLine.arguments.dropFirst(6))
        let resume = flags.contains("--resume")
        let cold = flags.contains("--cold")
        let warmup = flags.contains("--warmup")

        let rows = try loadCorpus(root: root)
        let pack = try? CharacterPackLoader.load(root: root.appendingPathComponent("characters"), id: "rebecca")
        let model = OllamaClient(trustedTransport: LocalOllamaTransport())
        let resolver = ModelCapabilityResolver(provider: model, ttl: 300)
        let capabilities = await resolver.capabilities(for: modelName)

        var settings = ComparisonProfile.settings()
        settings.name = modelName
        settings.capabilities = capabilities

        if warmup {
            for text in ["Привет", "Сколько будет 2+2?", "Спасибо"] {
                _ = try? await runCase(row: rows[0], text: text, mode: .auto,
                                       settings: settings, model: model, root: root,
                                       pack: pack, output: nil, repeatIndex: 0)
            }
            return
        }

        let existing = resume ? existingKeys(output) : []
        var modes = [modeArgument]
        if modeArgument == "mixed" { modes = ["fast", "thinking", "auto"] }
        let requestedIDs = ProcessInfo.processInfo.environment["REBECCAI_THINKING_IDS"]?
            .split(separator: ",").map(String.init) ?? []
        let baseRows = requestedIDs.isEmpty ? rows : rows.filter { requestedIDs.contains($0.id) }
        let selectedRows = cold ? Array(baseRows.prefix(1)) : baseRows
        for row in selectedRows {
            for mode in modes {
                let key = "\(row.id):\(mode)"
                if existing.contains(key) { continue }
                let result = try await runCase(row: row, text: row.text, mode: thinkingMode(mode),
                                               settings: settings, model: model, root: root,
                                               pack: pack, output: output, repeatIndex: repeatIndex)
                if let result { try append(result, to: output) }
            }
        }
    }

    private static func thinkingMode(_ value: String) -> ThinkingMode {
        switch value {
        case "fast": .never
        case "thinking": .always
        default: .auto
        }
    }

    private static func loadCorpus(root: URL) throws -> [CorpusRow] {
        let path = root.appendingPathComponent("tests/fixtures/thinking-policy-corpus.jsonl")
        let text = try String(contentsOf: path, encoding: .utf8)
        return text.split(separator: "\n").compactMap { line in
            guard let data = line.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(CorpusRow.self, from: data)
        }
    }

    private static func existingKeys(_ output: URL) -> Set<String> {
        guard let text = try? String(contentsOf: output, encoding: .utf8) else { return [] }
        return Set(text.split(separator: "\n").compactMap { line -> String? in
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = object["id"] as? String, let mode = object["mode"] as? String else { return nil }
            return "\(id):\(mode)"
        })
    }

    private static func append(_ result: ProbeResult, to output: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = try encoder.encode(result)
        data.append(0x0A)
        if !FileManager.default.fileExists(atPath: output.path) {
            FileManager.default.createFile(atPath: output.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
        try handle.synchronize()
    }

    private static func runCase(row: CorpusRow, text: String, mode: ThinkingMode,
                                settings: ModelSettings, model: OllamaClient, root: URL,
                                pack: CharacterPack?, output: URL?, repeatIndex: Int) async throws -> ProbeResult? {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("thinking-policy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        for (name, contents) in row.fixtures ?? [:] {
            let file = temporary.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: file, atomically: true, encoding: .utf8)
        }

        let text = text.replacingOccurrences(of: "{fixtures}", with: temporary.path)
        let attachments = (row.attachments ?? []).compactMap { item -> ChatAttachment? in
            guard let kind = AttachmentKind(rawValue: item.kind) else { return nil }
            let data = kind == .image ? redPNG : nil
            return ChatAttachment(kind: kind, displayName: item.displayName ?? item.fixture ?? "attachment",
                                  mimeType: item.mimeType ?? "application/octet-stream",
                                  byteCount: data?.count ?? 1, data: data)
        }
        var history = ConversationHistory()
        let messages = (row.history ?? []).map { OllamaMessage(role: $0.role, content: $0.text) }
        if messages.first?.role == "user", messages.last?.role == "assistant" {
            try? history.append(messages)
        }

        var runSettings = settings
        runSettings.thinkingMode = mode
        let system = FixtureSystem()
        let apps = FixtureApps()
        let links = FixtureLinks()
        let files = FixtureFiles(root: temporary.path)
        let log = CallLog()
        let runner = ToolRunner(registry: .builtins, approver: DenyApprover(), audit: NoopAudit())
        let safeRunner = SafeRunner(runner: runner, root: temporary.path, log: log)
        let loop = ToolLoop(model: model, runner: safeRunner)
        let context = ToolContext(system: system, files: files, desktopLinks: links,
                                  applicationTargets: apps)
        let capture = Capture()
        let started = Date()
        var result: ToolLoopResult?
        var errorText: String?
        var cancelled = false
        var clarification = false
        let cancelState = CancelState()

        let work = Task {
            try await loop.run(text: text, history: history, settings: runSettings, context: context,
                               speechStyle: pack?.manifest.speechStyle,
                               identity: pack?.manifest.identity,
                               conversationGuidance: pack?.manifest.conversationGuidance,
                               dialogueExamples: pack?.manifest.dialogueExamples,
                               attachments: attachments,
                               onThinking: { await capture.setDecision($0) },
                               onDelta: { _ in await capture.markDelta() },
                               onTelemetry: { await capture.setTelemetry($0) })
        }
        if let milliseconds = row.control?.cancel_after_ms {
            let canceller = Task {
                try? await Task.sleep(for: .milliseconds(milliseconds))
                await cancelState.request()
                work.cancel()
            }
            do { result = try await work.value }
            catch is CancellationError { cancelled = true }
            catch let error as PartialExecutionError { cancelled = error.cancelled; errorText = error.errorDescription }
            catch { errorText = error.localizedDescription }
            canceller.cancel()
        } else {
            do { result = try await work.value }
            catch is IntentChoiceRequired { clarification = true }
            catch is CancellationError { cancelled = true }
            catch let error as PartialExecutionError { cancelled = error.cancelled; errorText = error.errorDescription }
            catch { errorText = error.localizedDescription }
        }
        let cancelRequested = await cancelState.value()
        let finished = Date()
        let (decision, telemetry, firstDelta) = await capture.values()
        let calls = await log.snapshot()
        let total = Int(finished.timeIntervalSince(started) * 1000)
        let ttft = firstDelta.map { Int($0.timeIntervalSince(started) * 1000) } ?? total
        let outputCalls = calls.map { ProbeCall(name: $0.name, arguments: $0.arguments, ok: $0.ok, error: $0.error) }
        return ProbeResult(
            id: row.id, mode: modeValue(mode), repeatIndex: repeatIndex,
            reply: result?.reply ?? "", error: errorText,
            cancelled: cancelled, cancel_requested: cancelRequested, clarification: clarification,
            ttft_ms: max(0, ttft), total_ms: max(0, total),
            think_enabled: decision?.enabled == true, think_requested: decision?.requested == true,
            think_origin: decision?.origin.rawValue ?? "unknown",
            think_reasons: decision?.reasons ?? [], think_score: decision?.score ?? 0,
            recoveries: result?.recoveries ?? 0,
            thinking_in_turn: result?.turn.contains { $0.thinking != nil } ?? false,
            truncated: result?.reply.contains("Ответ модели обрезан") == true,
            tool_calls: outputCalls,
            prompt_tokens: telemetry?.promptTokens,
            generated_tokens: telemetry?.generatedTokens,
            tokens_per_second: telemetry?.tokensPerSecond
        )
    }

    private static func modeValue(_ mode: ThinkingMode) -> String {
        switch mode {
        case .never: "fast"
        case .always: "thinking"
        case .auto: "auto"
        }
    }
}

private struct DenyApprover: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { false }
}

private struct NoopAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
