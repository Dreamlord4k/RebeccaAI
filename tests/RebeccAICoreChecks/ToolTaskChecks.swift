import Foundation
import RebeccAICore

private actor TaskInvoker: ToolInvoking {
    var calls: [(String, [String: ToolValue])] = []
    let listed: [String]
    init(listed: [String] = []) { self.listed = listed }
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        calls.append((name, arguments))
        switch name {
        case "find_files": return .object(["paths": .array(listed.map { .string($0) }), "truncated": .boolean(false)])
        case "open_file", "write_text", "write_txt":
            return .object(["path": arguments["path"] ?? .string(""), "verified": .boolean(true)])
        case "daily_note": return .object(["message": .string("Создана daily-заметка.")])
        case "open_url": return .object(["urlDispatched": .boolean(true)])
        default: return .null
        }
    }
}

private actor TaskModel: OllamaChatting {
    let calls: [OllamaToolCall?]
    var requests: [[OllamaMessage]] = []
    init(_ calls: [OllamaToolCall?]) { self.calls = calls }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests.append(messages)
        let call = calls[min(requests.count - 1, calls.count - 1)]
        return OllamaMessage(role: "assistant", content: call == nil ? "Ответ" : "", toolCalls: call.map { [$0] })
    }
}

private actor RawCallModel: OllamaChatting {
    var requests = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        if requests == 1 {
            return OllamaMessage(role: "assistant", content: "open_url(url=\"https://example.com\")")
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}

private struct TaskAllow: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { true } }
private struct TaskAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

private func toolCall(_ name: String, _ arguments: [String: ToolValue]) -> OllamaToolCall {
    OllamaToolCall(id: UUID().uuidString, function: .init(name: name, arguments: arguments))
}

func toolTaskChecks() async -> [(String, Bool)] {
    let file = "/tmp/rebeccai-task-file.md"
    let context = UserRequestContext(text: "Пусть в \(file) будет строка «идея»")
    let directory = UserRequestContext(text: "Нужна новая директория /tmp/rebeccai-task-dir")
    let read = UserRequestContext(text: "Мне бы видеть содержимое \(file)")
    let negative = UserRequestContext(text: "Не создавай файл \(file)")
    let quoted = UserRequestContext(text: "Создай файл \(file) с текстом «создай /tmp/evil.txt»")
    let compound = UserRequestContext(text: "Создай /tmp/rebeccai-task-a.txt с «один» и папку /tmp/rebeccai-task-work.")
    let url = UserRequestContext(text: "Хочу, чтобы страница https://example.com/help появилась в браузере")
    let contextChecks = context.allows(.fileWrite) && context.filePaths.contains(file)
        && directory.allows(.directoryWrite) && directory.directoryPaths.contains("/tmp/rebeccai-task-dir")
        && !read.allows(.fileWrite)
        && !negative.allows(.fileWrite) && !negative.allows(.directoryWrite)
        && quoted.filePaths == [file]
        && compound.allows(.fileWrite) && compound.allows(.directoryWrite)
        && compound.filePaths.contains("/tmp/rebeccai-task-a.txt")
        && compound.directoryPaths.contains("/tmp/rebeccai-task-work")
        && url.urls.contains("https://example.com/help") && url.allows(.openURL)
        && RequestIntent.classify("Мне бы видеть содержимое \(file)") == .unclear
        && RequestIntent.classify("Мне понравился фильм про приложения") == .conversation

    let questionModel = TaskModel([nil])
    let questionInvoker = TaskInvoker()
    let question = try? await ToolLoop(model: questionModel, runner: questionInvoker)
        .run(text: "Создай текстовый файл с «готово»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let questionCalls = await questionInvoker.calls
    let asksForPath = question?.pending != nil && question?.reply.contains("Укажи полный путь") == true
        && question?.status == .needsClarification && questionCalls.isEmpty

    let writeInvoker = TaskInvoker()
    let writeModel = TaskModel([toolCall("write_text", ["path": .string(file), "text": .string("готово")]), nil])
    let continued: ToolLoopResult?
    do {
        continued = try await ToolLoop(model: writeModel, runner: writeInvoker)
            .run(text: file, history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(),
                 task: question?.pending)
    } catch {
        continued = nil
    }
    let writeCalls = await writeInvoker.calls.filter { $0.0 == "write_text" }
    let pathContinuation = continued?.pending == nil && continued?.status == .answered
        && writeCalls.count == 1 && continued?.completed.contains { $0.contains(file) } == true

    let unrelatedInvoker = TaskInvoker()
    let unrelatedModel = TaskModel([nil])
    let unrelated = try? await ToolLoop(model: unrelatedModel, runner: unrelatedInvoker)
        .run(text: "Привет", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(),
             task: question?.pending)
    let unrelatedCalls = await unrelatedInvoker.calls
    let unrelatedSafe = unrelated?.pending == nil && unrelatedCalls.isEmpty

    let listRunner = TaskInvoker(listed: ["/tmp/report-a.txt", "/tmp/report-b.txt"])
    let listModel = TaskModel([nil])
    let choice = try? await ToolLoop(model: listModel, runner: listRunner)
        .run(text: "Открой файл отчёт", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let choicePending = choice?.pending != nil && choice?.status == .needsClarification
        && choice?.reply.contains("1. /tmp/report-a.txt") == true
        && choice?.reply.contains("2. /tmp/report-b.txt") == true
    let choiceInvoker = TaskInvoker()
    let selected = try? await ToolLoop(model: TaskModel([nil]), runner: choiceInvoker)
        .run(text: "Второй", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(),
             task: choice?.pending)
    let choiceCalls = await choiceInvoker.calls
    let choiceContinuation = choicePending && selected?.completed.contains { $0.contains("/tmp/report-b.txt") } == true
        && choiceCalls.count == 1 && choiceCalls.first?.0 == "open_file"

    let readCall = toolCall("read_text", ["path": .string(file)])
    let readValue = ToolValue.object(["path": .string(file), "text": .string("данные"), "version": .string("v1")])
    let readContent = String(decoding: try! JSONEncoder().encode(readValue), as: UTF8.self)
    var history = ConversationHistory()
    try? history.append([OllamaMessage(role: "user", content: "Прочитай \(file)"),
                         OllamaMessage(role: "assistant", content: "", toolCalls: [readCall]),
                         OllamaMessage(role: "tool", content: readContent, toolName: "read_text", toolCallID: readCall.id),
                         OllamaMessage(role: "assistant", content: "Прочитано.")])
    let historyPath = HistoryReferences.lastReadPath(in: history)
    let openInvoker = TaskInvoker()
    let openModel = TaskModel([toolCall("open_file", ["path": .string(file)]), nil])
    let opened: ToolLoopResult?
    do {
        opened = try await ToolLoop(model: openModel, runner: openInvoker)
            .run(text: "Теперь открой её", history: history, settings: ModelSettings(), context: ToolContext())
    } catch {
        opened = nil
    }
    let openCalls = await openInvoker.calls
    let referenceOpen = opened != nil && openCalls.first?.0 == "open_file"
        && openCalls.first?.1["path"] == .string(file)

    let appendInvoker = TaskInvoker()
    let appendModel = TaskModel([toolCall("write_text", ["path": .string(file), "text": .string("вторая")]), nil])
    let appended = try? await ToolLoop(model: appendModel, runner: appendInvoker)
        .run(text: "Добавь туда строку «вторая»", history: history, settings: ModelSettings(), context: ToolContext())
    let appendCalls = await appendInvoker.calls
    let referenceWrite = appended != nil && appendCalls.first?.0 == "write_text"
        && appendCalls.first?.1["path"] == .string(file)

    var urlHistory = ConversationHistory()
    try? urlHistory.append([OllamaMessage(role: "user", content: "Открой https://example.com"),
                            OllamaMessage(role: "assistant", content: "Сайт открыт.")])
    let urlInvoker = TaskInvoker()
    let urlModel = TaskModel([toolCall("open_url", ["url": .string("https://example.com")]), nil])
    let urlResult = try? await ToolLoop(model: urlModel, runner: urlInvoker)
        .run(text: "Открой тот же сайт снова", history: urlHistory, settings: ModelSettings(), context: ToolContext())
    let urlCalls = await urlInvoker.calls
    let referenceURL = urlResult != nil && urlCalls.first?.0 == "open_url"
        && urlCalls.first?.1["url"] == .string("https://example.com")

    let fastRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/task-fast-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: fastRoot) }
    try? FileManager.default.createDirectory(at: fastRoot, withIntermediateDirectories: true)
    let fastFile = fastRoot.appendingPathComponent("new.txt").path
    let fastInvoker = TaskInvoker()
    let fast = try? await ToolLoop(model: TaskModel([nil]), runner: fastInvoker)
        .run(text: "Создай файл \(fastFile) с «x»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let fastCalls = await fastInvoker.calls
    let fastWrite = fast?.completed.contains { $0.contains(fastFile) } == true
        && fastCalls.first?.0 == "write_text" && fastCalls.first?.1["text"] == .string("x")

    let fastDirectory = fastRoot.appendingPathComponent("newdir").path
    let directoryInvoker = TaskInvoker()
    let directoryFast = try? await ToolLoop(model: TaskModel([nil]), runner: directoryInvoker)
        .run(text: "Создай папку \(fastDirectory)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let directoryCalls = await directoryInvoker.calls
    let fastDirectoryCreated = directoryFast?.completed.contains { $0.contains(fastDirectory) } == true
        && directoryCalls.first?.0 == "create_directory"

    let existingFile = fastRoot.appendingPathComponent("existing.txt").path
    try? "старое".write(toFile: existingFile, atomically: true, encoding: .utf8)
    let collisionInvoker = TaskInvoker()
    let collision = try? await ToolLoop(model: TaskModel([nil]), runner: collisionInvoker)
        .run(text: "Создай файл \(existingFile) с «новое»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let collisionCalls = await collisionInvoker.calls
    let collisionSafe = collision?.reply.contains("существует") == true && collisionCalls.isEmpty

    var dailySettings = ObsidianSettings()
    dailySettings.vaultPath = fastRoot.appendingPathComponent("vault").path
    dailySettings.vaultName = "Fixture"
    let dailyInvoker = TaskInvoker()
    let dailyFast = try? await ToolLoop(model: TaskModel([nil]), runner: dailyInvoker)
        .run(text: "Создай daily с «план» и открой её", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(obsidian: dailySettings))
    let dailyCalls = await dailyInvoker.calls
    let dailyExact = dailyCalls.first?.0 == "daily_note" && dailyCalls.first?.1["text"] == .string("план")
        && dailyCalls.first?.1["open"] == .boolean(true)

    let compoundRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/task-compound-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: compoundRoot) }
    try? FileManager.default.createDirectory(at: compoundRoot, withIntermediateDirectories: true)
    let compoundFile = compoundRoot.appendingPathComponent("a.txt").path
    let compoundDir = compoundRoot.appendingPathComponent("work").path
    let compoundInvoker = TaskInvoker()
    let compoundResult = try? await ToolLoop(model: TaskModel([nil]), runner: compoundInvoker)
        .run(text: "Создай \(compoundFile) с «один» и папку \(compoundDir)",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let compoundCalls = await compoundInvoker.calls
    let compoundFast = compoundResult?.completed.count == 2
        && compoundCalls.map(\.0) == ["write_text", "create_directory"]

    let reportFile = compoundRoot.appendingPathComponent("b.txt").path
    let reportInvoker = TaskInvoker(listed: ["/tmp/report-a.txt", "/tmp/report-b.txt"])
    let reportResult = try? await ToolLoop(model: TaskModel([nil]), runner: reportInvoker)
        .run(text: "Создай \(reportFile) с «два», затем открой отчёт",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let reportPending = reportResult?.status == .needsClarification
        && reportResult?.pending != nil && reportResult?.reply.contains("report-a.txt") == true
        && reportResult?.completed.contains { $0.contains(reportFile) } == true

    let appendRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/task-append-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: appendRoot) }
    try? FileManager.default.createDirectory(at: appendRoot, withIntermediateDirectories: true)
    let appendFile = appendRoot.appendingPathComponent("append.txt")
    try? "первая".write(to: appendFile, atomically: true, encoding: .utf8)
    var appendHistory = ConversationHistory()
    try? appendHistory.append([OllamaMessage(role: "user", content: "Прочитай \(appendFile.path)"),
                               OllamaMessage(role: "assistant", content: "Прочитано.")])
    let appendRunner = ToolRunner(registry: .builtins, approver: TaskAllow(), audit: TaskAudit())
    let appendResult = try? await ToolLoop(model: TaskModel([nil]), runner: appendRunner)
        .run(text: "Добавь туда строку «вторая»", history: appendHistory,
             settings: ModelSettings(), context: ToolContext())
    let appendContent = try? String(contentsOf: appendFile, encoding: .utf8)
    let appendWorks = appendResult?.status == .answered && appendContent == "первая\nвторая"

    let rawInvoker = TaskInvoker()
    let rawResult = try? await ToolLoop(model: RawCallModel(), runner: rawInvoker)
        .run(text: "Открой тот же сайт снова", history: urlHistory, settings: ModelSettings(), context: ToolContext())
    let rawCalls = await rawInvoker.calls
    let rawCallRecovered = rawResult?.status == .answered && rawCalls.first?.0 == "open_url"
        && rawCalls.first?.1["url"] == .string("https://example.com")

    let memoryRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/task-memory-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: memoryRoot) }
    let memory = MemoryService(store: MemoryStore(file: memoryRoot.appendingPathComponent("memory.json")))
    _ = try? await memory.remember(text: "чай", kind: .preference, scope: .global)
    _ = try? await memory.remember(text: "кофе", kind: .preference, scope: .global)
    let memoryRunner = ToolRunner(registry: .builtins, approver: TaskAllow(), audit: TaskAudit())
    let bridge = MemoryChatBridge(runner: memoryRunner, memory: memory)
    let memoryQuestion = try? await bridge.respond(text: "Забудь предпочтение про напитки", hasAttachments: false)
    let memoryPending = memoryQuestion?.pending != nil
        && memoryQuestion?.reply.contains("чай") == true && memoryQuestion?.reply.contains("кофе") == true
    let memoryContinued = try? await bridge.respond(text: "Про кофе", hasAttachments: false,
                                                    task: memoryQuestion?.pending)
    let remaining: [String]
    do { remaining = try await memory.list().records.map(\.text) } catch { remaining = [] }
    let memoryContinuation = memoryPending && memoryContinued != nil && remaining == ["чай"]

    let compoundMemoryRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/task-memory-compound-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: compoundMemoryRoot) }
    let compoundMemory = MemoryService(store: MemoryStore(file: compoundMemoryRoot.appendingPathComponent("memory.json")))
    let compoundBridge = MemoryChatBridge(
        runner: ToolRunner(registry: .builtins, approver: TaskAllow(), audit: TaskAudit()),
        memory: compoundMemory)
    let memoryCompoundResult = try? await compoundBridge.respond(
        text: "Запомни, что я люблю чай, и покажи сохранённое.", hasAttachments: false)
    let compoundText = (try? await compoundMemory.list().records.map(\.text)) ?? []
    let memoryCompound = compoundText == ["люблю чай"] && memoryCompoundResult?.reply.contains("Сохранено") == true

    return [
        ("request context separates desired state from quoted data", contextChecks),
        ("missing path becomes a typed continuation", asksForPath),
        ("path reply continues the same write once", pathContinuation),
        ("unrelated reply does not resume a pending path", unrelatedSafe),
        ("listed files become a typed choice", choicePending),
        ("file choice opens only the selected result", choiceContinuation),
        ("read history exposes the previous file target", historyPath == file),
        ("read history resolves an explicit file reference", referenceOpen),
        ("read history resolves a write-through reference", referenceWrite),
        ("previous user URL resolves a site reference", referenceURL),
        ("raw single function call in content is recovered once", rawCallRecovered),
        ("memory choice selects one record and keeps the other", memoryContinuation),
        ("remember-and-show saves only the requested memory", memoryCompound),
        ("explicit file creation uses the shared write path", fastWrite),
        ("explicit directory creation uses the shared path", fastDirectoryCreated),
        ("append continues the read file with its version", appendWorks),
        ("existing file collision is reported without a write", collisionSafe),
        ("daily quoted content is preserved exactly", dailyExact),
        ("compound file and directory use one deterministic path", compoundFast),
        ("compound write and open returns a typed file choice", reportPending),
    ]
}
