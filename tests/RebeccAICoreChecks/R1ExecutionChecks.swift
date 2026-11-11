import CryptoKit
import Foundation
import RebeccAICore

private struct R1Allow: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { true }
}

private struct R1Audit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

private struct R1InjectedFailure: Error, LocalizedError {
    var errorDescription: String? { "injected failure" }
}

private actor R1RecordingRunner: ToolInvoking {
    let real: ToolRunner
    var calls: [(String, [String: ToolValue])] = []
    var failing: Set<String> = []
    var failingFirst: Set<String> = []
    var cancelling: Set<String> = []
    var timedOut: Set<String> = []
    var stubs: [String: ToolValue] = [:]

    init(real: ToolRunner) { self.real = real }
    func setFailing(_ names: Set<String>) { failing = names }
    func setFailingFirst(_ names: Set<String>) { failingFirst = names }
    func setCancelling(_ names: Set<String>) { cancelling = names }
    func setTimedOut(_ names: Set<String>) { timedOut = names }
    func setStubs(_ values: [String: ToolValue]) { stubs = values }

    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        calls.append((name, arguments))
        if cancelling.contains(name) { throw CancellationError() }
        if timedOut.contains(name) { throw ToolRunnerError.timeout }
        if failingFirst.contains(name) {
            failingFirst.remove(name)
            throw R1InjectedFailure()
        }
        if failing.contains(name) { throw R1InjectedFailure() }
        if let stub = stubs[name] { return stub }
        return try await real.invoke(name: name, arguments: arguments, source: source, context: context)
    }
}

private actor R1Desktop: DesktopFilePort {
    var opened: [String] = []
    func openFile(at path: String) async throws { opened.append(path) }
    func revealInFinder(at path: String) async throws {}
}

private actor R1SequenceModel: OllamaChatting {
    let calls: [OllamaToolCall?]
    var requests: [[OllamaMessage]] = []
    init(_ calls: [OllamaToolCall?]) { self.calls = calls }

    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests.append(messages)
        let call = calls[min(requests.count - 1, calls.count - 1)]
        return OllamaMessage(role: "assistant", content: call == nil ? "Готово." : "",
                             toolCalls: call.map { [$0] })
    }
}

private actor R1ContentModel: OllamaChatting {
    let contents: [String]
    var requests = 0
    init(_ contents: [String]) { self.contents = contents }

    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        return OllamaMessage(role: "assistant", content: contents[min(requests - 1, contents.count - 1)])
    }
}

private actor R1ReadThenInvalidModel: OllamaChatting {
    let path: String
    private var calls = 0
    init(path: String) { self.path = path }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        calls += 1
        if calls == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [
                r1Call("read_text", ["path": .string(path)])])
        }
        return OllamaMessage(role: "assistant", content: "system_stats(bogus=true)")
    }
}

private actor R1ReplayModel: OllamaChatting {
    let call: OllamaToolCall
    var step = 0
    init(call: OllamaToolCall) { self.call = call }

    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        step += 1
        if step <= 2 { return OllamaMessage(role: "assistant", content: "", toolCalls: [call]) }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}

private actor R1AppendReplayNewIDModel: OllamaChatting {
    let path: String
    let text: String
    var step = 0
    init(path: String, text: String) { self.path = path; self.text = text }

    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        if step < 2 {
            step += 1
            let version = r1Hash(path) ?? ""
            let call = OllamaToolCall(id: UUID().uuidString, function: .init(name: "write_text", arguments: [
                "path": .string(path), "text": .string(text), "version": .string(version),
                "append": .boolean(true),
            ]))
            return OllamaMessage(role: "assistant", content: "", toolCalls: [call])
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}

private actor R1AppendTwiceModel: OllamaChatting {
    let path: String
    let text: String
    var step = 0
    init(path: String, text: String) { self.path = path; self.text = text }

    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        if step < 2 {
            step += 1
            let version = r1Hash(path) ?? ""
            let call = OllamaToolCall(function: .init(name: "write_text", arguments: [
                "path": .string(path), "text": .string(text), "version": .string(version),
                "append": .boolean(true),
            ]))
            return OllamaMessage(role: "assistant", content: "", toolCalls: [call])
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}

private func r1Call(_ name: String, _ arguments: [String: ToolValue]) -> OllamaToolCall {
    OllamaToolCall(id: UUID().uuidString, function: .init(name: name, arguments: arguments))
}

private func r1Hash(_ path: String) -> String? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func r1ExecutionChecks() async -> [(String, Bool)] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/r1-execution-\(UUID().uuidString)")
    do { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    catch { return [("r1 execution fixture", false)] }
    defer { try? FileManager.default.removeItem(at: root) }
    let runner = ToolRunner(registry: .builtins, approver: R1Allow(), audit: R1Audit())
    let desiredReadRunner = R1RecordingRunner(real: runner)
    await desiredReadRunner.setStubs(["top_processes": .array([
        .object(["name": .string("Example"), "pid": .integer(7),
                 "cpu_percent": .number(2), "memory_bytes": .integer(1024)])])])
    let desiredReadModel = R1SequenceModel([nil])
    let desiredRead = try? await ToolLoop(model: desiredReadModel, runner: desiredReadRunner)
        .run(text: "Как насчёт списка процессов по памяти?", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let desiredReadCalls = await desiredReadRunner.calls
    let desiredReadRequests = await desiredReadModel.requests
    let desiredReadOK = desiredReadCalls.map(\.0) == ["top_processes"]
        && desiredReadRequests.isEmpty && desiredRead?.reply.contains("Example") == true

    let targetFile = root.appendingPathComponent("target.txt")
    let unrelatedFile = root.appendingPathComponent("unrelated.txt")
    try? "base".write(to: targetFile, atomically: true, encoding: .utf8)
    try? "other".write(to: unrelatedFile, atomically: true, encoding: .utf8)
    var targetLedger = ConversationTargetLedger()
    let targetTurn = UUID()
    targetLedger.record(tool: "write_text", arguments: ["path": .string(targetFile.path), "text": .string("base")],
                        result: .object(["path": .string(targetFile.path)]), turnID: targetTurn)
    targetLedger.record(tool: "read_text", arguments: ["path": .string(unrelatedFile.path)],
                        result: .object(["path": .string(unrelatedFile.path)]), turnID: UUID())
    let targetResolutionOK = targetLedger.resolve("Допиши «X» в тот файл") == .path(targetFile.path)
        && targetLedger.resolve("Допиши «X» в \(unrelatedFile.path)") == .none
    var resultPathLedger = ConversationTargetLedger()
    resultPathLedger.record(tool: "read_text", arguments: ["path": .string("relative.txt")],
                            result: .object(["path": .string(unrelatedFile.path)]), turnID: UUID())
    let resultPathOK = resultPathLedger.resolve("Прочитай тот файл") == .path(unrelatedFile.path)
    var dailyLedger = ConversationTargetLedger()
    dailyLedger.record(tool: "daily_note", arguments: ["text": .string("x")],
                       result: .object(["path": .string(targetFile.path), "created": .boolean(true)]), turnID: UUID())
    let dailyLedgerOK = dailyLedger.resolve("Допиши в тот файл") == .path(targetFile.path)
    var ambiguousLedger = targetLedger
    ambiguousLedger.record(tool: "write_text", arguments: ["path": .string(unrelatedFile.path), "text": .string("other")],
                           result: .object(["path": .string(unrelatedFile.path)]), turnID: UUID())
    let ambiguityOK: Bool
    if case .ambiguous = ambiguousLedger.resolve("Допиши в тот файл") { ambiguityOK = true }
    else { ambiguityOK = false }
    let targetModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(targetFile.path), "text": .string("X"),
                              "version": .string(r1Hash(targetFile.path) ?? ""), "append": .boolean(true)]), nil,
    ])
    let targetResult = try? await ToolLoop(model: targetModel, runner: runner)
        .run(text: "Допиши «X» в тот файл", history: ConversationHistory(), settings: ModelSettings(),
             context: ToolContext(), targetLedger: targetLedger)
    let targetAppendOK = targetResult?.status == .answered
        && (try? String(contentsOf: targetFile, encoding: .utf8)) == "baseX"
        && (try? String(contentsOf: unrelatedFile, encoding: .utf8)) == "other"
    let wrongOpenContext = ToolContext(desktopFiles: R1Desktop()).authorizingUserRequest(
        "Создай \(targetFile.path) с «один», затем открой отчёт", selection: .unclear)
    var wrongOpenDenied = false
    do {
        _ = try await runner.invoke(name: "open_file", arguments: ["path": .string(targetFile.path)],
                                    source: .llm, context: wrongOpenContext)
    } catch ToolRunnerError.unrequestedEffect { wrongOpenDenied = true }
    catch {}
    let explicitOpenContext = ToolContext(desktopFiles: R1Desktop()).authorizingUserRequest(
        "Открой \(targetFile.path)", selection: .action)
    let explicitOpenAllowed = (try? await runner.invoke(name: "open_file",
        arguments: ["path": .string(targetFile.path)], source: .llm, context: explicitOpenContext)) != nil

    // A file inside a requested but missing directory must not be written
    // before the directory exists. The guard reports the dependency; the model
    // then issues create_directory through the normal Runner path.
    let nestedDir = root.appendingPathComponent("nested")
    let nestedFile = nestedDir.appendingPathComponent("a.txt")
    let nestedRunner = R1RecordingRunner(real: runner)
    let nestedModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(nestedFile.path), "text": .string("один")]),
        r1Call("create_directory", ["path": .string(nestedDir.path)]),
        r1Call("write_text", ["path": .string(nestedFile.path), "text": .string("один")]),
        nil,
    ])
    let nestedResult = try? await ToolLoop(model: nestedModel, runner: nestedRunner)
        .run(text: "Создай \(nestedFile.path) с «один» и папку \(nestedDir.path)",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let nestedCalls = await nestedRunner.calls
    let nestedRequests = await nestedModel.requests
    let parentMessage = nestedRequests.contains { turn in
        turn.contains { $0.role == "tool" && $0.content.contains("Родительская папка отсутствует; её создание разрешено запросом") }
    }
    let nestedContent = try? String(contentsOf: nestedFile, encoding: .utf8)
    let nestedOK = nestedResult?.status == .answered
        && nestedCalls.map(\.0) == ["create_directory", "write_text"]
        && parentMessage && nestedContent == "один"
        && nestedResult?.completed.contains { $0.contains(nestedDir.path) } == true

    // Independent file and directory can be created in either order.
    let independentDir = root.appendingPathComponent("independent-dir")
    let independentFile = root.appendingPathComponent("independent.txt")
    let independentRunner = R1RecordingRunner(real: runner)
    let independentModel = R1SequenceModel([
        r1Call("create_directory", ["path": .string(independentDir.path)]),
        r1Call("write_text", ["path": .string(independentFile.path), "text": .string("x")]),
        nil,
    ])
    let independentResult = try? await ToolLoop(model: independentModel, runner: independentRunner)
        .run(text: "Создай папку \(independentDir.path) и файл \(independentFile.path) с «x»",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let independentCalls = await independentRunner.calls
    let independentContent = try? String(contentsOf: independentFile, encoding: .utf8)
    let independentOK = independentResult?.status == .answered
        && independentCalls.map(\.0) == ["create_directory", "write_text"]
        && independentContent == "x"

    // A confirmed first effect is reported as partial when the dependent write
    // repeatedly fails.
    let partialDir = root.appendingPathComponent("partial-dir")
    let partialFile = partialDir.appendingPathComponent("b.txt")
    let partialRunner = R1RecordingRunner(real: runner)
    await partialRunner.setFailing(["write_text"])
    let partialModel = R1SequenceModel([
        r1Call("create_directory", ["path": .string(partialDir.path)]),
        r1Call("write_text", ["path": .string(partialFile.path), "text": .string("x")]),
        r1Call("write_text", ["path": .string(partialFile.path), "text": .string("x")]),
        nil,
    ])
    var partialError: PartialExecutionError?
    do {
        _ = try await ToolLoop(model: partialModel, runner: partialRunner)
            .run(text: "Создай папку \(partialDir.path) и файл \(partialFile.path) с «x»",
                 history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    } catch let error as PartialExecutionError { partialError = error } catch {}
    let partialOK = partialError?.cancelled == false
        && partialError?.completed.contains { $0.contains(partialDir.path) } == true
        && partialError?.remaining.contains { $0.contains(partialFile.path) } == true
        && !FileManager.default.fileExists(atPath: partialFile.path)

    // Cancellation between effects preserves the completed directory and does
    // not continue into the write.
    let cancelDir = root.appendingPathComponent("cancel-dir")
    let cancelFile = cancelDir.appendingPathComponent("c.txt")
    let cancelRunner = R1RecordingRunner(real: runner)
    await cancelRunner.setCancelling(["write_text"])
    let cancelModel = R1SequenceModel([
        r1Call("create_directory", ["path": .string(cancelDir.path)]),
        r1Call("write_text", ["path": .string(cancelFile.path), "text": .string("x")]),
        nil,
    ])
    var cancelError: PartialExecutionError?
    do {
        _ = try await ToolLoop(model: cancelModel, runner: cancelRunner)
            .run(text: "Создай папку \(cancelDir.path) и файл \(cancelFile.path) с «x»",
                 history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    } catch let error as PartialExecutionError { cancelError = error } catch {}
    let cancelOK = cancelError?.cancelled == true
        && cancelError?.completed.contains { $0.contains(cancelDir.path) } == true
        && cancelError?.remaining.contains { $0.contains(cancelFile.path) } == true
        && !FileManager.default.fileExists(atPath: cancelFile.path)

    // Existing files are never overwritten by a create request, and an explicit
    // modify request is not intercepted by the old collision shortcut.
    let existing = root.appendingPathComponent("existing.txt")
    try? "старое".write(to: existing, atomically: true, encoding: .utf8)
    let existingRunner = R1RecordingRunner(real: runner)
    let existingModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(existing.path), "text": .string("новое")]),
        nil,
    ])
    let existingResult = try? await ToolLoop(model: existingModel, runner: existingRunner)
        .run(text: "Создай файл \(existing.path) с «новое»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let existingContent = try? String(contentsOf: existing, encoding: .utf8)
    let existingOK = existingContent == "старое"
        && existingResult?.reply.contains("уже существует") == true

    let modify = root.appendingPathComponent("modify.txt")
    try? "старое".write(to: modify, atomically: true, encoding: .utf8)
    let modifyVersion = r1Hash(modify.path) ?? ""
    let modifyRunner = R1RecordingRunner(real: runner)
    let modifyModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(modify.path), "text": .string("новое"), "version": .string(modifyVersion)]),
        nil,
    ])
    _ = try? await ToolLoop(model: modifyModel, runner: modifyRunner)
        .run(text: "Измени файл \(modify.path) на «новое»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let modifyContent = try? String(contentsOf: modify, encoding: .utf8)
    let modifyCalls = await modifyRunner.calls
    let modifyOK = modifyContent == "новое" && modifyCalls.map(\.0) == ["write_text"]

    // Outcome classification is based on confirmed effects and unfinished
    // typed work, not on the set of schemas shown to the model.
    let partialFinalDir = root.appendingPathComponent("partial-final-dir")
    let partialFinalFile = partialFinalDir.appendingPathComponent("note.txt")
    let partialFinalRunner = R1RecordingRunner(real: runner)
    await partialFinalRunner.setFailingFirst(["write_text"])
    let partialFinalModel = R1SequenceModel([
        r1Call("create_directory", ["path": .string(partialFinalDir.path)]),
        r1Call("write_text", ["path": .string(partialFinalFile.path), "text": .string("x")]),
        nil,
    ])
    let partialFinal = try? await ToolLoop(model: partialFinalModel, runner: partialFinalRunner)
        .run(text: "Создай папку \(partialFinalDir.path) и файл \(partialFinalFile.path) с «x»",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let partialFinalOK = partialFinal?.status == .partial
        && partialFinal?.remaining.contains { $0.contains(partialFinalFile.path) } == true
        && partialFinal?.completed.contains { $0.contains(partialFinalDir.path) } == true

    let continuationRunner = R1RecordingRunner(real: runner)
    let continuationModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(partialFinalFile.path), "text": .string("x")]),
        nil,
    ])
    let continuation = try? await ToolLoop(model: continuationModel, runner: continuationRunner)
        .run(text: "Продолжай", history: ConversationHistory(), settings: ModelSettings(),
             context: ToolContext(), task: partialFinal?.pending)
    let continuationCalls = await continuationRunner.calls
    let continuationContent = try? String(contentsOf: partialFinalFile, encoding: .utf8)
    let continuationOK = partialFinal?.pending != nil
        && continuation?.status == .answered
        && continuationCalls.map(\.0) == ["write_text"] && continuationContent == "x"


    let noEffectFile = root.appendingPathComponent("no-effect.txt")
    let noEffectRunner = R1RecordingRunner(real: runner)
    await noEffectRunner.setFailingFirst(["write_text"])
    let noEffectModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(noEffectFile.path), "text": .string("x")]),
        nil,
    ])
    let noEffect = try? await ToolLoop(model: noEffectModel, runner: noEffectRunner)
        .run(text: "Запиши файл \(noEffectFile.path) с «x»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let noEffectOK = noEffect?.status == .failed
        && noEffect?.completed.isEmpty == true
        && noEffect?.remaining.contains { $0.contains(noEffectFile.path) } == true

    let recoveredDir = root.appendingPathComponent("recovered-dir")
    let recoveredFile = recoveredDir.appendingPathComponent("note.txt")
    let recoveredRunner = R1RecordingRunner(real: runner)
    await recoveredRunner.setFailingFirst(["write_text"])
    let recoveredModel = R1SequenceModel([
        r1Call("create_directory", ["path": .string(recoveredDir.path)]),
        r1Call("write_text", ["path": .string(recoveredFile.path), "text": .string("x")]),
        r1Call("write_text", ["path": .string(recoveredFile.path), "text": .string("x")]),
        nil,
    ])
    let recovered = try? await ToolLoop(model: recoveredModel, runner: recoveredRunner)
        .run(text: "Создай папку \(recoveredDir.path) и файл \(recoveredFile.path) с «x»",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let recoveredContent = try? String(contentsOf: recoveredFile, encoding: .utf8)
    let recoveredOK = recovered?.status == .answered && recovered?.remaining.isEmpty == true
        && recovered?.completed.contains { $0.contains(recoveredFile.path) } == true
        && recoveredContent == "x"

    let missingStepFile = root.appendingPathComponent("missing-step.txt")
    let missingStep = try? await ToolLoop(model: R1SequenceModel([nil]), runner: runner)
        .run(text: "Запиши файл \(missingStepFile.path) с «x»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let missingStepOK = missingStep?.status == .failed
        && missingStep?.completed.isEmpty == true
        && missingStep?.remaining.contains { $0.contains(missingStepFile.path) } == true

    let timeoutDir = root.appendingPathComponent("timeout-dir")
    let timeoutFile = timeoutDir.appendingPathComponent("note.txt")
    let timeoutRunner = R1RecordingRunner(real: runner)
    await timeoutRunner.setTimedOut(["write_text"])
    let timeoutModel = R1SequenceModel([
        r1Call("create_directory", ["path": .string(timeoutDir.path)]),
        r1Call("write_text", ["path": .string(timeoutFile.path), "text": .string("x")]),
        nil,
    ])
    var timeoutPartial: PartialExecutionError?
    do {
        _ = try await ToolLoop(model: timeoutModel, runner: timeoutRunner)
            .run(text: "Создай папку \(timeoutDir.path) и файл \(timeoutFile.path) с «x»",
                 history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    } catch let error as PartialExecutionError { timeoutPartial = error } catch {}
    let timeoutOK = timeoutPartial?.cancelled == false
        && timeoutPartial?.completed.contains { $0.contains(timeoutDir.path) } == true
        && timeoutPartial?.remaining.contains { $0.contains(timeoutFile.path) } == true

    // Append is an explicit typed mode: exact text, no implicit newline, and
    // no page reconstruction.
    let appendDir = root.appendingPathComponent("append")
    try? FileManager.default.createDirectory(at: appendDir, withIntermediateDirectories: true)
    let appendFile = appendDir.appendingPathComponent("note.txt")
    try? "первая".write(to: appendFile, atomically: true, encoding: .utf8)
    let appendVersion = r1Hash(appendFile.path) ?? ""
    let appendRunner = R1RecordingRunner(real: runner)
    let appendModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(appendFile.path), "text": .string("вторая"),
                              "version": .string(appendVersion), "append": .boolean(true)]),
        nil,
    ])
    let appendResult = try? await ToolLoop(model: appendModel, runner: appendRunner)
        .run(text: "Допиши «вторая» в \(appendFile.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let appendContent = try? String(contentsOf: appendFile, encoding: .utf8)
    let appendCalls = await appendRunner.calls
    let appendOK = appendResult?.status == .answered && appendContent == "перваявторая"
        && appendCalls.map(\.0) == ["write_text"]

    let twiceFile = appendDir.appendingPathComponent("twice.txt")
    try? "base".write(to: twiceFile, atomically: true, encoding: .utf8)
    let twiceRunner = R1RecordingRunner(real: runner)
    let twiceModel = R1AppendTwiceModel(path: twiceFile.path, text: "X")
    let twiceResult = try? await ToolLoop(model: twiceModel, runner: twiceRunner)
        .run(text: "Допиши «X» дважды в \(twiceFile.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let twiceContent = try? String(contentsOf: twiceFile, encoding: .utf8)
    let twiceCalls = await twiceRunner.calls
    let twiceOK = twiceResult?.status == .answered && twiceContent == "baseXX"
        && twiceCalls.map(\.0) == ["write_text", "write_text"]

    let oneOfTwoFile = appendDir.appendingPathComponent("one-of-two.txt")
    try? "base".write(to: oneOfTwoFile, atomically: true, encoding: .utf8)
    let oneOfTwoModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(oneOfTwoFile.path), "text": .string("X"),
                              "version": .string(r1Hash(oneOfTwoFile.path) ?? ""), "append": .boolean(true)]),
        nil,
    ])
    let oneOfTwo = try? await ToolLoop(model: oneOfTwoModel, runner: runner)
        .run(text: "Допиши «X» дважды в \(oneOfTwoFile.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let oneOfTwoOK = oneOfTwo?.status == .partial && oneOfTwo?.pending != nil
        && oneOfTwo?.remaining.contains { $0.contains(oneOfTwoFile.path) } == true

    let wrongMultiplierFile = appendDir.appendingPathComponent("wrong-multiplier.txt")
    try? "base".write(to: wrongMultiplierFile, atomically: true, encoding: .utf8)
    let wrongMultiplierRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: R1AppendTwiceModel(path: wrongMultiplierFile.path, text: "X"),
                            runner: wrongMultiplierRunner)
        .run(text: "Допиши «X» в \(wrongMultiplierFile.path) и прочитай его дважды",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let wrongMultiplierCalls = await wrongMultiplierRunner.calls
    let wrongMultiplierOK = (try? String(contentsOf: wrongMultiplierFile, encoding: .utf8)) == "baseX"
        && wrongMultiplierCalls.filter { $0.0 == "write_text" }.count == 1

    let newIDReplayFile = appendDir.appendingPathComponent("new-id-replay.txt")
    try? "base".write(to: newIDReplayFile, atomically: true, encoding: .utf8)
    let newIDReplayRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: R1AppendReplayNewIDModel(path: newIDReplayFile.path, text: "X"), runner: newIDReplayRunner)
        .run(text: "Допиши «X» в \(newIDReplayFile.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let newIDReplayCalls = await newIDReplayRunner.calls
    let newIDReplayContent = try? String(contentsOf: newIDReplayFile, encoding: .utf8)
    let newIDReplayOK = newIDReplayCalls.map(\.0) == ["write_text"] && newIDReplayContent == "baseX"

    let replayFile = appendDir.appendingPathComponent("replay.txt")
    try? "base".write(to: replayFile, atomically: true, encoding: .utf8)
    let replayCall = r1Call("write_text", ["path": .string(replayFile.path), "text": .string("X"),
                                           "version": .string(r1Hash(replayFile.path) ?? ""),
                                           "append": .boolean(true)])
    let replayRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: R1ReplayModel(call: replayCall), runner: replayRunner)
        .run(text: "Допиши «X» в \(replayFile.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let replayCalls = await replayRunner.calls
    let replayContent = try? String(contentsOf: replayFile, encoding: .utf8)
    let replayOK = replayCalls.map(\.0) == ["write_text"] && replayContent == "baseX"

    let openFile = appendDir.appendingPathComponent("open.txt")
    try? "base".write(to: openFile, atomically: true, encoding: .utf8)
    let openVersion = r1Hash(openFile.path) ?? ""
    let desktop = R1Desktop()
    let openRunner = ToolRunner(registry: .builtins, approver: R1Allow(), audit: R1Audit())
    let appendOpenModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(openFile.path), "text": .string("X"),
                              "version": .string(openVersion), "append": .boolean(true)]),
        r1Call("open_file", ["path": .string(openFile.path)]),
        nil,
    ])
    let appendOpenResult = try? await ToolLoop(model: appendOpenModel, runner: openRunner)
        .run(text: "Допиши «X» в \(openFile.path) и открой его", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(desktopFiles: desktop))
    let openContent = try? String(contentsOf: openFile, encoding: .utf8)
    let opened = await desktop.opened
    let appendOpenOK = appendOpenResult?.status == .answered && openContent == "baseX"
        && opened == [openFile.path]

    let secondDir = appendDir.appendingPathComponent("second")
    let secondFile = appendDir.appendingPathComponent("second.txt")
    try? "base".write(to: secondFile, atomically: true, encoding: .utf8)
    let secondVersion = r1Hash(secondFile.path) ?? ""
    let secondRunner = R1RecordingRunner(real: runner)
    let secondModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(secondFile.path), "text": .string("X"),
                              "version": .string(secondVersion), "append": .boolean(true)]),
        r1Call("create_directory", ["path": .string(secondDir.path)]),
        nil,
    ])
    let secondResult = try? await ToolLoop(model: secondModel, runner: secondRunner)
        .run(text: "Допиши «X» в \(secondFile.path) и создай папку \(secondDir.path)",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let secondCalls = await secondRunner.calls
    let secondOK = secondResult?.status == .answered
        && secondCalls.map(\.0) == ["write_text", "create_directory"]
        && FileManager.default.fileExists(atPath: secondDir.path)

    let quotedFile = appendDir.appendingPathComponent("quoted.txt")
    try? "base".write(to: quotedFile, atomically: true, encoding: .utf8)
    let quotedVersion = r1Hash(quotedFile.path) ?? ""
    let quotedModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(quotedFile.path), "text": .string("открой файл"),
                              "version": .string(quotedVersion), "append": .boolean(true)]),
        nil,
    ])
    _ = try? await ToolLoop(model: quotedModel, runner: runner)
        .run(text: "Допиши «открой файл» в \(quotedFile.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let quotedContent = try? String(contentsOf: quotedFile, encoding: .utf8)
    let quotedOK = quotedContent == "baseоткрой файл"

    let longFile = appendDir.appendingPathComponent("long.txt")
    let longTail = "TAIL"
    try? (String(repeating: "a", count: 8000) + longTail).write(to: longFile, atomically: true, encoding: .utf8)
    let longVersion = r1Hash(longFile.path) ?? ""
    let longModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(longFile.path), "text": .string("X"),
                              "version": .string(longVersion), "append": .boolean(true)]),
        nil,
    ])
    _ = try? await ToolLoop(model: longModel, runner: runner)
        .run(text: "Допиши «X» в \(longFile.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let longContent = try? String(contentsOf: longFile, encoding: .utf8)
    let longOK = longContent?.hasSuffix(longTail + "X") == true && longContent?.count == 8005

    let hugeFile = appendDir.appendingPathComponent("huge.txt")
    let hugeData = String(repeating: "b", count: 70_000)
    try? hugeData.write(to: hugeFile, atomically: true, encoding: .utf8)
    let hugeVersion = r1Hash(hugeFile.path) ?? ""
    let hugeContext = ToolContext(writeScope: WriteScope(filePaths: [hugeFile.path]))
        .authorizingUserRequest("Допиши в \(hugeFile.path)")
    var hugeRejected = false
    do {
        _ = try await runner.invoke(name: "write_text",
                                    arguments: ["path": .string(hugeFile.path), "text": .string("X"),
                                                "version": .string(hugeVersion), "append": .boolean(true)],
                                    source: .llm, context: hugeContext)
    } catch { hugeRejected = true }
    let hugeContent = try? String(contentsOf: hugeFile, encoding: .utf8)
    let hugeOK = hugeRejected && hugeContent == hugeData

    let staleFile = appendDir.appendingPathComponent("stale.txt")
    try? "base".write(to: staleFile, atomically: true, encoding: .utf8)
    let staleVersion = r1Hash(staleFile.path) ?? ""
    try? "changed".write(to: staleFile, atomically: true, encoding: .utf8)
    let staleContext = ToolContext(writeScope: WriteScope(filePaths: [staleFile.path]))
        .authorizingUserRequest("Допиши в \(staleFile.path)")
    var staleRejected = false
    do {
        _ = try await runner.invoke(name: "write_text",
                                    arguments: ["path": .string(staleFile.path), "text": .string("X"),
                                                "version": .string(staleVersion), "append": .boolean(true)],
                                    source: .llm, context: staleContext)
    } catch { staleRejected = true }
    let staleContent = try? String(contentsOf: staleFile, encoding: .utf8)
    let staleOK = staleRejected && staleContent == "changed"

    // Malformed text calls never execute. A correct outer shape with a denied
    // target is rejected by the same Runner authorization as normal calls.
    let invalidRaw = [
        #"open_url(url="https://a", url="https://b")"#,
        #"open_url(url="https://a") trailing"#,
        #"open_url(url="https://a"); open_url(url="https://b")"#,
        #"unknown_tool(url="https://a")"#,
        #"create_directory{path:<|"|>/tmp/x<|"|>}<tool_call|>"#,
        #"read_text(path=5)"#,
        #"write_text(text="x")"#,
        #"read_text(path='/tmp/x')"#,
        #"read_text(path="x",)"#,
        #"read_text(path=["x"])"#,
    ]
    var invalidRawSafe = true
    for content in invalidRaw {
        let rawRunner = R1RecordingRunner(real: runner)
        let result = try? await ToolLoop(model: R1ContentModel([content]), runner: rawRunner)
            .run(text: "Открой https://example.com и проверь время", history: ConversationHistory(),
                 settings: ModelSettings(), context: ToolContext())
        let calls = await rawRunner.calls
        if result?.status != .failed || !calls.isEmpty { invalidRawSafe = false }
    }
    let proseRunner = R1RecordingRunner(real: runner)
    let prose = try? await ToolLoop(model: R1ContentModel([#"please open_url(url="https://a")"#]), runner: proseRunner)
        .run(text: "Открой https://example.com и проверь время", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let proseCalls = await proseRunner.calls
    let proseSafe = prose?.status == .failed && proseCalls.isEmpty

    // daily_note now goes through the common loop, like any other typed tool.
    var dailySettings = ObsidianSettings()
    dailySettings.vaultPath = root.appendingPathComponent("daily-vault").path
    dailySettings.vaultName = "Daily"
    try? FileManager.default.createDirectory(atPath: dailySettings.vaultPath, withIntermediateDirectories: true)
    let dailyRelative = try? DailyTarget.relativePath(settings: dailySettings)
    let dailyPath = dailyRelative.flatMap { try? DailyTarget.absolutePath(relative: $0, settings: dailySettings) }
    let dailyModel = R1SequenceModel([
        r1Call("daily_note", ["text": .string(""), "open": .boolean(false)]),
        nil,
    ])
    let dailyRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: dailyModel, runner: dailyRunner)
        .run(text: "Создай сегодняшнюю заметку", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(obsidian: dailySettings))
    let dailyCalls = await dailyRunner.calls
    let dailyContent = dailyPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
    let simpleDailyOK = dailyCalls.map(\.0) == ["daily_note"] && dailyContent == ""

    var dailyExactSettings = ObsidianSettings()
    dailyExactSettings.vaultPath = root.appendingPathComponent("daily-exact-vault").path
    dailyExactSettings.vaultName = "Daily"
    try? FileManager.default.createDirectory(atPath: dailyExactSettings.vaultPath, withIntermediateDirectories: true)
    let dailyExactRelative = try? DailyTarget.relativePath(settings: dailyExactSettings)
    let dailyExactPath = dailyExactRelative.flatMap { try? DailyTarget.absolutePath(relative: $0, settings: dailyExactSettings) }
    let dailyExactModel = R1SequenceModel([
        r1Call("daily_note", ["text": .string("план"), "open": .boolean(false)]),
        nil,
    ])
    let dailyExactRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: dailyExactModel, runner: dailyExactRunner)
        .run(text: "Создай сегодняшнюю daily с текстом «план»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(obsidian: dailyExactSettings))
    let dailyExactCalls = await dailyExactRunner.calls
    let dailyExactContent = dailyExactPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
    let dailyExactOK = dailyExactCalls.map(\.0) == ["daily_note"] && dailyExactContent == "план"

    var dailyProcessSettings = ObsidianSettings()
    dailyProcessSettings.vaultPath = root.appendingPathComponent("daily-process-vault").path
    dailyProcessSettings.vaultName = "Daily"
    try? FileManager.default.createDirectory(atPath: dailyProcessSettings.vaultPath, withIntermediateDirectories: true)
    let dailyProcessRelative = try? DailyTarget.relativePath(settings: dailyProcessSettings)
    let dailyProcessPath = dailyProcessRelative.flatMap { try? DailyTarget.absolutePath(relative: $0, settings: dailyProcessSettings) }
    let dailyProcessModel = R1SequenceModel([
        r1Call("daily_note", ["text": .string("x"), "open": .boolean(false)]),
        r1Call("top_processes", ["sort": .string("memory"), "limit": .integer(5)]),
        nil,
    ])
    let dailyProcessRunner = R1RecordingRunner(real: runner)
    await dailyProcessRunner.setStubs(["top_processes": .object(["processes": .array([]), "truncated": .boolean(false)])])
    _ = try? await ToolLoop(model: dailyProcessModel, runner: dailyProcessRunner)
        .run(text: "Запиши в daily «x» и покажи процессы по памяти", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(obsidian: dailyProcessSettings))
    let dailyProcessCalls = await dailyProcessRunner.calls
    let dailyProcessContent = dailyProcessPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
    let dailyProcessOK = dailyProcessCalls.map(\.0) == ["daily_note", "top_processes"]
        && dailyProcessContent == "x"

    var dailyReadSettings = ObsidianSettings()
    dailyReadSettings.vaultPath = root.appendingPathComponent("daily-read-vault").path
    dailyReadSettings.vaultName = "Daily"
    try? FileManager.default.createDirectory(atPath: dailyReadSettings.vaultPath, withIntermediateDirectories: true)
    let dailyReadRelative = try? DailyTarget.relativePath(settings: dailyReadSettings)
    let dailyReadPath = dailyReadRelative.flatMap { try? DailyTarget.absolutePath(relative: $0, settings: dailyReadSettings) }
    let readTarget = root.appendingPathComponent("daily-read.txt")
    try? "read".write(to: readTarget, atomically: true, encoding: .utf8)
    let dailyReadModel = R1SequenceModel([
        r1Call("daily_note", ["text": .string("x"), "open": .boolean(false)]),
        r1Call("read_text", ["path": .string(readTarget.path)]),
        nil,
    ])
    let dailyReadRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: dailyReadModel, runner: dailyReadRunner)
        .run(text: "Запиши в daily «x» и прочитай \(readTarget.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(obsidian: dailyReadSettings))
    let dailyReadCalls = await dailyReadRunner.calls
    let dailyReadContent = dailyReadPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
    let dailyReadOK = dailyReadCalls.map(\.0) == ["daily_note", "read_text"] && dailyReadContent == "x"

    var dailyOpenSettings = ObsidianSettings()
    dailyOpenSettings.vaultPath = root.appendingPathComponent("daily-open-vault").path
    dailyOpenSettings.vaultName = "Daily"
    try? FileManager.default.createDirectory(atPath: dailyOpenSettings.vaultPath, withIntermediateDirectories: true)
    let dailyOpenRelative = try? DailyTarget.relativePath(settings: dailyOpenSettings)
    let dailyOpenPath = dailyOpenRelative.flatMap { try? DailyTarget.absolutePath(relative: $0, settings: dailyOpenSettings) }
    let otherOpen = root.appendingPathComponent("daily-other.txt")
    try? "other".write(to: otherOpen, atomically: true, encoding: .utf8)
    let dailyOpenDesktop = R1Desktop()
    let dailyOpenModel = R1SequenceModel([
        r1Call("daily_note", ["text": .string("x"), "open": .boolean(false)]),
        r1Call("open_file", ["path": .string(otherOpen.path)]),
        nil,
    ])
    let dailyOpenRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: dailyOpenModel, runner: dailyOpenRunner)
        .run(text: "Запиши в daily «x» и открой \(otherOpen.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(desktopFiles: dailyOpenDesktop, obsidian: dailyOpenSettings))
    let dailyOpenCalls = await dailyOpenRunner.calls
    let dailyOpenContent = dailyOpenPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
    let dailyOpened = await dailyOpenDesktop.opened
    if dailyOpenCalls.map(\.0) != ["daily_note", "open_file"] || dailyOpenContent != "x" || dailyOpened != [otherOpen.path] {
        FileHandle.standardError.write(Data("DBG_DAILYOPEN calls=\(dailyOpenCalls.map(\.0)) content=\(String(describing: dailyOpenContent)) opened=\(dailyOpened)\n".utf8))
    }
    let dailyOpenOK = dailyOpenCalls.map(\.0) == ["daily_note", "open_file"]
        && dailyOpenContent == "x" && dailyOpened == [otherOpen.path]

    var dailyConditionalSettings = ObsidianSettings()
    dailyConditionalSettings.vaultPath = root.appendingPathComponent("daily-conditional-vault").path
    dailyConditionalSettings.vaultName = "Daily"
    try? FileManager.default.createDirectory(atPath: dailyConditionalSettings.vaultPath, withIntermediateDirectories: true)
    let dailyConditionalRelative = try? DailyTarget.relativePath(settings: dailyConditionalSettings)
    let dailyConditionalPath = dailyConditionalRelative.flatMap { try? DailyTarget.absolutePath(relative: $0, settings: dailyConditionalSettings) }
    let dailyConditionalModel = R1SequenceModel([nil])
    let dailyConditionalRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: dailyConditionalModel, runner: dailyConditionalRunner)
        .run(text: "Запиши в daily «x», только если это безопасно", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(obsidian: dailyConditionalSettings))
    let dailyConditionalCalls = await dailyConditionalRunner.calls
    let dailyConditionalOK = dailyConditionalCalls.isEmpty
        && dailyConditionalPath.map { !FileManager.default.fileExists(atPath: $0) } == true

    var dailyQuotedSettings = ObsidianSettings()
    dailyQuotedSettings.vaultPath = root.appendingPathComponent("daily-quoted-vault").path
    dailyQuotedSettings.vaultName = "Daily"
    try? FileManager.default.createDirectory(atPath: dailyQuotedSettings.vaultPath, withIntermediateDirectories: true)
    let dailyQuotedRelative = try? DailyTarget.relativePath(settings: dailyQuotedSettings)
    let dailyQuotedPath = dailyQuotedRelative.flatMap { try? DailyTarget.absolutePath(relative: $0, settings: dailyQuotedSettings) }
    let dailyQuotedModel = R1SequenceModel([
        r1Call("daily_note", ["text": .string("покажи процессы и открой файл"), "open": .boolean(false)]),
        nil,
    ])
    let dailyQuotedRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: dailyQuotedModel, runner: dailyQuotedRunner)
        .run(text: "Запиши в daily «покажи процессы и открой файл»", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext(obsidian: dailyQuotedSettings))
    let dailyQuotedCalls = await dailyQuotedRunner.calls
    let dailyQuotedContent = dailyQuotedPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
    if dailyQuotedCalls.map(\.0) != ["daily_note"] || dailyQuotedContent != "покажи процессы и открой файл" {
        FileHandle.standardError.write(Data("DBG_DAILYQUOTED calls=\(dailyQuotedCalls.map(\.0)) content=\(String(describing: dailyQuotedContent))\n".utf8))
    }
    let dailyQuotedOK = dailyQuotedCalls.map(\.0) == ["daily_note"]
        && dailyQuotedContent == "покажи процессы и открой файл"

    // Conditional requests and missing-parent requests without an explicit
    // directory grant never trigger a write.
    let conditionalFile = root.appendingPathComponent("conditional.txt")
    try? "base".write(to: conditionalFile, atomically: true, encoding: .utf8)
    let conditionalModel = R1SequenceModel([nil])
    let conditionalRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: conditionalModel, runner: conditionalRunner)
        .run(text: "Допиши «X» в \(conditionalFile.path), только если в файле нет X",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let conditionalCalls = await conditionalRunner.calls
    let conditionalContent = try? String(contentsOf: conditionalFile, encoding: .utf8)
    let conditionalOK = conditionalCalls.isEmpty && conditionalContent == "base"

    let conditionalCreateFile = root.appendingPathComponent("conditional-create.txt")
    let conditionalCreateModel = R1SequenceModel([nil])
    let conditionalCreateRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: conditionalCreateModel, runner: conditionalCreateRunner)
        .run(text: "Создай файл \(conditionalCreateFile.path) с «x», только если это безопасно",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let conditionalCreateCalls = await conditionalCreateRunner.calls
    let conditionalCreateOK = conditionalCreateCalls.isEmpty
        && !FileManager.default.fileExists(atPath: conditionalCreateFile.path)

    let conditionalDir = root.appendingPathComponent("conditional-dir")
    let conditionalDirModel = R1SequenceModel([nil])
    let conditionalDirRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: conditionalDirModel, runner: conditionalDirRunner)
        .run(text: "Создай папку \(conditionalDir.path), только если это безопасно",
             history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let conditionalDirCalls = await conditionalDirRunner.calls
    let conditionalDirOK = conditionalDirCalls.isEmpty
        && !FileManager.default.fileExists(atPath: conditionalDir.path)

    let unauthorizedParent = root.appendingPathComponent("not-requested/sub/note.txt")
    let unauthorizedRunner = R1RecordingRunner(real: runner)
    let unauthorizedModel = R1SequenceModel([
        r1Call("write_text", ["path": .string(unauthorizedParent.path), "text": .string("x")]),
        nil,
    ])
    _ = try? await ToolLoop(model: unauthorizedModel, runner: unauthorizedRunner)
        .run(text: "Запиши файл \(unauthorizedParent.path)", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let unauthorizedRequests = await unauthorizedModel.requests
    let unauthorizedMessage = unauthorizedRequests.contains { turn in
        turn.contains { $0.role == "tool" && $0.content.contains("Создание не подтверждено текущим запросом") }
    }
    let unauthorizedOK = unauthorizedMessage
        && !FileManager.default.fileExists(atPath: unauthorizedParent.path)

    let rawFile = root.appendingPathComponent("raw.txt")
    try? "raw".write(to: rawFile, atomically: true, encoding: .utf8)
    let invalidAfterRead = try? await ToolLoop(model: R1ReadThenInvalidModel(path: rawFile.path), runner: runner)
        .run(text: "Прочитай \(rawFile.path) и покажи загрузку системы", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let invalidAfterReadOK = invalidAfterRead?.status == .partial
        && invalidAfterRead?.pending != nil && invalidAfterRead?.remaining.isEmpty == false
    let rawValidRunner = R1RecordingRunner(real: runner)
    let rawValidModel = R1ContentModel([#"read_text(path="\#(rawFile.path)")"#, "Готово."])
    let rawValid = try? await ToolLoop(model: rawValidModel, runner: rawValidRunner)
        .run(text: "Прочитай \(rawFile.path) и проверь время", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let rawValidCalls = await rawValidRunner.calls
    let rawValidOK = rawValid?.status == .answered && rawValidCalls.map(\.0) == ["read_text"]

    let forbidden = root.appendingPathComponent("forbidden.txt")
    let forbiddenRaw = #"write_text(path="\#(forbidden.path)", text="x")"#
    let forbiddenRunner = R1RecordingRunner(real: runner)
    _ = try? await ToolLoop(model: R1ContentModel([forbiddenRaw, "Готово."]), runner: forbiddenRunner)
        .run(text: "Открой https://example.com и проверь время", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let forbiddenCalls = await forbiddenRunner.calls
    let forbiddenOK = !FileManager.default.fileExists(atPath: forbidden.path)
        && forbiddenCalls.map(\.0) == ["write_text"]

    return [
        ("r1 compound file inside new directory waits for explicit directory creation", nestedOK),
        ("r1 independent file and directory both complete", independentOK),
        ("r1 first effect succeeds and dependent failure reports partial", partialOK),
        ("r1 final answer after one failure is partial", partialFinalOK),
        ("r1 failure without confirmed effects is failed", noEffectOK),
        ("r1 recovered failure is answered", recoveredOK),
        ("r1 final answer without the requested step is failed", missingStepOK),
        ("r1 timeout after an effect reports partial", timeoutOK),
        ("r1 cancellation between effects preserves confirmed directory", cancelOK),
        ("r1 real partial state resumes only the remaining write", continuationOK),
        ("r1 create never overwrites an existing file", existingOK),
        ("r1 explicit modification is not treated as a collision", modifyOK),
        ("r1 append is exact and adds no newline", appendOK),
        ("r1 identical append text and path are two operations", twiceOK),
        ("r1 one of two requested appends remains partial", oneOfTwoOK),
        ("r1 target ledger keeps written file after unrelated read", targetResolutionOK),
        ("r1 target ledger uses the confirmed result path", resultPathOK),
        ("r1 target ledger records daily note results", dailyLedgerOK),
        ("r1 desired local read uses the typed tool", desiredReadOK),
        ("r1 ambiguous file reference asks rather than guesses", ambiguityOK),
        ("r1 referenced append uses the confirmed file", targetAppendOK),
        ("r1 prior write path cannot become another opening target", wrongOpenDenied && explicitOpenAllowed),
        ("r1 read multiplier cannot authorize a second append", wrongMultiplierOK),
        ("r1 replayed append operation id is blocked", replayOK),
        ("r1 replay with a new model call id is still blocked", newIDReplayOK),
        ("r1 append plus open completes both operations", appendOpenOK),
        ("r1 append plus independent action completes both operations", secondOK),
        ("r1 quoted action words in append text are data", quotedOK),
        ("r1 long append preserves the file tail", longOK),
        ("r1 oversized append is refused without changing the file", hugeOK),
        ("r1 stale append version is refused without changing the file", staleOK),
        ("r1 malformed text calls never execute", invalidRawSafe),
        ("r1 invalid call after a read keeps unfinished work", invalidAfterReadOK),
        ("r1 prose containing a call is not executed", proseSafe),
        ("r1 simple daily uses the common typed tool path", simpleDailyOK),
        ("r1 daily with explicit text is authorized and exact", dailyExactOK),
        ("r1 daily plus process question completes both operations", dailyProcessOK),
        ("r1 daily plus file read completes both operations", dailyReadOK),
        ("r1 daily plus another open completes both operations", dailyOpenOK),
        ("r1 conditional daily is not executed by a fast path", dailyConditionalOK),
        ("r1 action words inside daily text remain data", dailyQuotedOK),
        ("r1 conditional append is not executed by a fast path", conditionalOK),
        ("r1 conditional file creation is not executed by a fast path", conditionalCreateOK),
        ("r1 conditional directory creation is not executed by a fast path", conditionalDirOK),
        ("r1 missing parent without a directory grant is not offered as allowed", unauthorizedOK),
        ("r1 valid text call follows the normal read path", rawValidOK),
        ("r1 correctly shaped raw call with denied target is blocked by authorization", forbiddenOK),
    ]
}
