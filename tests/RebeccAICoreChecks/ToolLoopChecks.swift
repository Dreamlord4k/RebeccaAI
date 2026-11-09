import Foundation
import RebeccAICore

private actor LoopEffects {
    var count = 0
    func record() { count += 1 }
}
private enum LoopWrite: Tool {
    static let definition = ToolDefinition(name: "loop_write", description: "Test write.", fields: [], risk: .write)
    static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Test write" }
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        await loopEffects.record(); return .string("done")
    }
}
private enum LoopRead: Tool {
    static let definition = ToolDefinition(name: "loop_read", description: "Test read.", fields: [], risk: .read)
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { .string("read result") }
}
private let loopEffects = LoopEffects()
private actor LoopModel: OllamaChatting {
    let replies: [OllamaMessage]
    var received: [[OllamaMessage]] = []
    var receivedTools: [[ToolValue]] = []
    var receivedSettings: [ModelSettings] = []
    init(_ replies: [OllamaMessage]) { self.replies = replies }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        received.append(messages)
        receivedTools.append(tools)
        receivedSettings.append(settings)
        return replies[min(received.count - 1, replies.count - 1)]
    }
}
private enum ScriptedLoopStep: Sendable {
    case reply(OllamaMessage)
    case failure(OllamaError)
}
private actor ScriptedLoopModel: OllamaChatting {
    let steps: [ScriptedLoopStep]
    var received: [[OllamaMessage]] = []
    var receivedTools: [[ToolValue]] = []
    var receivedSettings: [ModelSettings] = []
    init(_ steps: [ScriptedLoopStep]) { self.steps = steps }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        received.append(messages)
        receivedTools.append(tools)
        receivedSettings.append(settings)
        switch steps[min(received.count - 1, steps.count - 1)] {
        case .reply(let message): return message
        case .failure(let error): throw error
        }
    }
}
private struct DispatchedInvoker: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue { .object(["urlDispatched": .boolean(true)]) }
}
private struct FailShellInvoker: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        .object(["exitCode": .integer(7), "stdout": .string(""), "stderr": .string("ошибка")])
    }
}
private actor CompoundInvoker: ToolInvoking {
    var names: [String] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        names.append(name)
        if name == "open_site" { return .object(["urlDispatched": .boolean(true)]) }
        if name == "top_processes" { return .object(["processes": .array([.object(["name": .string("A")])])]) }
        return .null
    }
}
private actor CancelAfterReadModel: OllamaChatting {
    var rounds = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        rounds += 1
        if rounds == 1 { return call("loop_read") }
        throw CancellationError()
    }
}
private actor FailingLoopInvoker: ToolInvoking {
    var count = 0
    let succeedFirst: Bool
    init(succeedFirst: Bool = false) { self.succeedFirst = succeedFirst }
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        count += 1
        if succeedFirst && count == 1 { return .string("read result") }
        throw ToolRunnerError.invalidArguments("path")
    }
}
private actor ReadFailWriteOkInvoker: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        if name == "loop_read" { throw ToolRunnerError.invalidArguments("path") }
        return .string("written")
    }
}
private actor LookupInvoker: ToolInvoking {
    var names: [String] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        names.append(name)
        return .object(["applications": .array([]), "inaccessibleDirectories": .array([])])
    }
}
private actor OnceFailInvoker: ToolInvoking {
    var count = 0
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        count += 1
        if count == 1 { throw ToolRunnerError.invalidArguments("path") }
        return .string("read result")
    }
}
private let testPlan: @Sendable (String) -> Set<String> = { _ in
    ["loop_read", "loop_write", "run_shell", "obsidian_open", "open_app_named", "open_site", "top_processes"]
}
private struct SuggestedApplicationPort: ApplicationTargetPort {
    func findApplications(named name: String) async -> ApplicationCatalogResult {
        let app = TargetCandidate(id: "textedit", label: "TextEdit", kind: .application, source: .applicationCatalog, address: "/Applications/TextEdit.app", bundleIdentifier: "com.apple.TextEdit")
        return ApplicationCatalogResult(candidates: name == "TextEdit" ? [app] : [], inaccessibleDirectories: [])
    }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus { throw DesktopLinkError.unavailable }
}
private struct LoopAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private actor LoopApproval: ToolApprover {
    let allow: Bool
    var requests = 0
    init(_ allow: Bool) { self.allow = allow }
    func approve(_ request: ApprovalRequest) async throws -> Bool { requests += 1; return allow }
}
private actor SlowLoopApproval: ToolApprover {
    var started = false
    func approve(_ request: ApprovalRequest) async throws -> Bool {
        started = true
        try await Task.sleep(nanoseconds: 1_000_000_000)
        return true
    }
}
private func call(_ name: String) -> OllamaMessage {
    OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: name, arguments: [:]))])
}
private func thinkingOnly(_ text: String = "размышление") -> OllamaMessage {
    OllamaMessage(role: "assistant", content: "", thinking: text)
}
private struct SystemStatsInvoker: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        guard name == "system_stats" else { return .null }
        return .object([
            "cpu_percent": .number(12.5),
            "memory_used_bytes": .integer(1_000_000_000),
            "memory_total_bytes": .integer(2_000_000_000),
            "disk_available_bytes": .integer(3_000_000_000),
            "disk_total_bytes": .integer(4_000_000_000),
            "battery_percent": .null,
        ])
    }
}
func toolLoopChecks() async -> [(String, Bool)] {
    let registry = ToolRegistry(Array(ToolRegistry.builtins.tools.values) + [RegisteredTool(LoopRead.self), RegisteredTool(LoopWrite.self)])
    let approval = LoopApproval(false)
    let runner = ToolRunner(registry: registry, approver: approval, audit: LoopAudit())
    let model = LoopModel([call("loop_read"), OllamaMessage(role: "assistant", content: "Готово")])
    let result = try? await ToolLoop(model: model, runner: runner, registry: registry, plan: testPlan).run(text: "прочитай", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(), userName: "Syntax")
    let received = await model.received
    let readWorked = result?.reply == "Готово" && received.count == 2 && received[0].first?.content.contains("Syntax") == true && received[1].contains { $0.role == "tool" && $0.content.contains("read result") }
    let denyModel = LoopModel([call("loop_write"), OllamaMessage(role: "assistant", content: "Отменено")])
    var deniedStop = false
    do { _ = try await ToolLoop(model: denyModel, runner: runner, registry: registry, plan: testPlan).run(text: "запиши", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    catch ToolLoopError.declined { deniedStop = true } catch {}
    let denyReceived = await denyModel.received
    let calls = await loopEffects.count
    let approvals = await approval.requests
    let denied = deniedStop && calls == 0 && approvals == 1 && denyReceived.count == 1
    let unknownModel = LoopModel([call("not_a_tool"), OllamaMessage(role: "assistant", content: "Ошибка")])
    let unknownResult = try? await ToolLoop(model: unknownModel, runner: runner, registry: registry, plan: testPlan).run(text: "проверь", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let unknownMessages = await unknownModel.received
    let unknown = unknownResult?.reply == "Ошибка" && unknownMessages.count == 2 &&
        unknownMessages[1].contains { $0.role == "tool" && $0.content.contains("tool_unavailable") }
    let replanModel = LoopModel([call("not_a_tool"), call("loop_read"), OllamaMessage(role: "assistant", content: "Готово")])
    let replanResult = try? await ToolLoop(model: replanModel, runner: runner, registry: registry, plan: testPlan).run(text: "проверь", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let replanMessages = await replanModel.received
    let replanned = replanResult?.reply == "Готово" && replanMessages.count == 3 &&
        replanMessages[2].contains { $0.role == "tool" && $0.content.contains("read result") }
    let expansionModel = LoopModel([call("loop_read"), call("loop_read"), OllamaMessage(role: "assistant", content: "Готово")])
    let expansionResult = try? await ToolLoop(model: expansionModel, runner: runner, registry: registry, plan: { _ in ["loop_write"] }).run(text: "проверь", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let expansionMessages = await expansionModel.received
    let readExpanded = expansionResult?.reply == "Готово" && expansionMessages.count == 3 &&
        expansionMessages[1].contains { $0.role == "tool" && $0.content.contains("read_tool_added") } &&
        expansionMessages[2].contains { $0.role == "tool" && $0.content.contains("read result") }
    let altered = OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "loop_read", arguments: ["path": .string("different")]))])
    let failingModel = LoopModel([call("loop_read"), altered])
    var failureStopped = false
    do { _ = try await ToolLoop(model: failingModel, runner: FailingLoopInvoker(), registry: registry, plan: testPlan).run(text: "проверь", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    catch ToolLoopError.repeatedFailure { failureStopped = true } catch {}
    let partialModel = LoopModel([call("loop_read"), altered, OllamaMessage(role: "assistant", content: "Всё готово")])
    let partial = try? await ToolLoop(model: partialModel, runner: FailingLoopInvoker(succeedFirst: true), registry: registry, plan: testPlan).run(text: "сделай", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let noFalseSuccess = partial?.reply.contains("Не удалось выполнить") == true &&
        partial?.reply.contains("Уже выполнено") == true && partial?.reply.contains("loop_read") == true

    let createAfterReadModel = LoopModel([
        call("loop_read"),
        OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "loop_write", arguments: [:]))]),
        OllamaMessage(role: "assistant", content: "Готово."),
    ])
    let createAfterRead = try? await ToolLoop(model: createAfterReadModel, runner: ReadFailWriteOkInvoker(),
                                               registry: registry, plan: testPlan)
        .run(text: "создай", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let createAfterReadReply = createAfterRead?.reply ?? ""
    let createAfterReadHonest = !createAfterReadReply.contains("Не удалось выполнить")
        && createAfterReadReply.contains("Диагностика")
        && createAfterRead?.turn.contains { $0.toolName == "loop_write" } == true

    let claimModel = LoopModel([OllamaMessage(role: "assistant", content: "Готово, записала в /tmp/x.md")])
    let claimResult = try? await ToolLoop(model: claimModel, runner: runner, registry: registry, plan: testPlan).run(text: "запиши привет в /tmp/x.md", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let falseClaimRejected = claimResult?.reply.contains("Не подтверждено") == true && claimResult?.reply.contains("Готово") == true

    let siteCall = OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_site", arguments: ["name": .string("ulearn")]))])
    let processesCall = OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "top_processes", arguments: ["sort": .string("cpu"), "limit": .integer(3)]))])
    let compoundModel = LoopModel([siteCall, processesCall, OllamaMessage(role: "assistant", content: "Вот результат.")])
    let compoundRunner = CompoundInvoker()
    let compound = try? await ToolLoop(model: compoundModel, runner: compoundRunner, registry: registry, plan: testPlan).run(text: "Открой ulearn и покажи процессы", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let compoundNames = await compoundRunner.names
    let compoundKept = compoundNames == ["open_site", "top_processes"] &&
        compound?.reply.contains("Вот результат") == true && compound?.reply.contains("Ссылка передана") == true &&
        compound?.reply.contains("Проверенные действия") == true && compound?.reply.contains("top_processes") == true

    let cancelModel = CancelAfterReadModel()
    var cancelledPartial: PartialExecutionError?
    do { _ = try await ToolLoop(model: cancelModel, runner: runner, registry: registry, plan: testPlan).run(text: "прочитай", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    catch let error as PartialExecutionError { cancelledPartial = error } catch {}
    let cancellationKept = cancelledPartial?.cancelled == true && cancelledPartial?.completed == ["loop_read"] &&
        cancelledPartial?.errorDescription?.contains("Запрос остановлен") == true

    let siteAfterRead = OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_site", arguments: ["name": .string("неизвестный")]))])
    let choiceModel = LoopModel([call("loop_read"), siteAfterRead])
    var partialChoice: PartialChoiceError?
    do { _ = try await ToolLoop(model: choiceModel, runner: runner, registry: registry, plan: testPlan).run(text: "прочитай и открой неизвестный", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    catch let error as PartialChoiceError { partialChoice = error } catch {}
    var choiceKept = false
    if let partialChoice, partialChoice.completed == ["loop_read"] {
        if case .website(let choice) = partialChoice.choice, choice.name == "неизвестный" { choiceKept = true }
    }
    let resumedModel = LoopModel([call("loop_read"), siteAfterRead, siteAfterRead, call("loop_read"), OllamaMessage(role: "assistant", content: "Продолжила запрос")])
    let resumed = try? await ToolLoop(model: resumedModel, runner: runner, registry: registry, plan: testPlan).run(
        text: "прочитай и открой неизвестный", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(),
        onChoice: { choice, completed in
            guard case .website = choice, completed == ["loop_read"] else { throw ConversationError.invalidTurn }
            return .object(["urlDispatched": .boolean(true)])
        })
    let resumedMessages = await resumedModel.received
    let resumedAfterChoice = resumed?.reply.contains("Продолжила запрос") == true && resumedMessages.count == 5 &&
        resumedMessages[2].contains { $0.role == "tool" && $0.toolName == "open_site" } &&
        resumedMessages[3].contains { $0.role == "tool" && $0.content.contains("повтор заблокирован") }
    let proposedApp = OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_app_named", arguments: ["name": .string("TextEdit")]))])
    let appResumeModel = LoopModel([call("loop_read"), proposedApp, call("loop_read"), OllamaMessage(role: "assistant", content: "Продолжила запрос")])
    let appResume = try? await ToolLoop(model: appResumeModel, runner: runner, registry: registry, plan: testPlan).run(
        text: "прочитай и открой неизвестную программу", history: ConversationHistory(), settings: ModelSettings(),
        context: ToolContext(applicationTargets: SuggestedApplicationPort()), onChoice: { choice, completed in
            guard case .application = choice, completed == ["loop_read"] else { throw ConversationError.invalidTurn }
            return .object(["status": .string("active")])
        })
    let appResumeMessages = await appResumeModel.received
    let appResumed = appResume?.reply.contains("Продолжила запрос") == true && appResumeMessages.count == 4
    let findUnknown = OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "find_apps", arguments: ["name": .string("неизвестный")]))])
    let semanticResumeModel = LoopModel([call("loop_read"), findUnknown, OllamaMessage(role: "assistant", content: "Не нашла"),
                                         OllamaMessage(role: "assistant", content: "TextEdit"), call("loop_read"),
                                         OllamaMessage(role: "assistant", content: "Продолжила запрос")])
    let semanticResume = try? await ToolLoop(model: semanticResumeModel, runner: runner, registry: registry,
        plan: { _ in testPlan("").union(["find_apps"]) }).run(
            text: "прочитай и открой неизвестный редактор", history: ConversationHistory(), settings: ModelSettings(),
            context: ToolContext(applicationTargets: SuggestedApplicationPort()), onChoice: { choice, completed in
                guard case .application = choice, completed.contains("loop_read") else { throw ConversationError.invalidTurn }
                return .object(["status": .string("active")])
            })
    let semanticMessages = await semanticResumeModel.received
    let semanticResumed = semanticResume?.reply.contains("Продолжила запрос") == true && semanticMessages.count == 6
    let openModel = LoopModel([call("obsidian_open"), OllamaMessage(role: "assistant", content: "Заметка открыта")])
    let openResult = try? await ToolLoop(model: openModel, runner: DispatchedInvoker(), registry: registry, plan: testPlan).run(text: "открой", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let dispatchAccurate = openResult?.reply.contains("отображение окна не проверено") == true
    let shellModel = LoopModel([call("run_shell"), OllamaMessage(role: "assistant", content: "Всё готово")])
    let shellResult = try? await ToolLoop(model: shellModel, runner: FailShellInvoker(), registry: registry, plan: testPlan).run(text: "выполни", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let shellFailure = shellResult?.reply.contains("кодом 7") == true
    let guessedURL = OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_url", arguments: ["url": .string("https://ulearn.ru")]))])
    let guessModel = LoopModel([guessedURL])
    var guessBlocked = false
    do { _ = try await ToolLoop(model: guessModel, runner: runner, registry: registry, plan: testPlan).run(text: "открой ulearn", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    catch ToolLoopError.disallowedTool { guessBlocked = true } catch {}
    let proposalCall = OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_app_named", arguments: ["name": .string("TextEdit")]))])
    let proposalModel = LoopModel([proposalCall])
    var proposalShown = false
    do { _ = try await ToolLoop(model: proposalModel, runner: runner, registry: registry, plan: testPlan).run(text: "открой блокнот", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(applicationTargets: SuggestedApplicationPort())) }
    catch let choice as ApplicationChoiceRequired { proposalShown = choice.candidates.first?.label == "TextEdit" } catch {}
    let semanticModel = LoopModel([OllamaMessage(role: "assistant", content: "TextEdit")])
    var semanticChoice = false
    do { _ = try await ToolLoop(model: semanticModel, runner: runner, registry: registry, plan: testPlan).run(text: "открой блокнот", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(applicationTargets: SuggestedApplicationPort())) }
    catch let choice as ApplicationChoiceRequired { semanticChoice = choice.candidates.first?.label == "TextEdit" } catch {}
    let repeatModel = LoopModel([call("loop_read")])
    var limited = false
    do { _ = try await ToolLoop(model: repeatModel, runner: runner, registry: registry, plan: testPlan).run(text: "проверь", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    catch is PartialExecutionError { limited = true } catch {}
    let stopped = Task { try await ToolLoop(model: model, runner: runner, registry: registry, plan: testPlan).run(text: "проверь", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    stopped.cancel()
    var cancelled = false
    do { _ = try await stopped.value } catch is CancellationError { cancelled = true } catch {}
    let slowApproval = SlowLoopApproval()
    let slowRunner = ToolRunner(registry: registry, approver: slowApproval, audit: LoopAudit())
    let waitingModel = LoopModel([call("loop_write")])
    let waiting = Task { try await ToolLoop(model: waitingModel, runner: slowRunner, registry: registry, plan: testPlan).run(text: "запиши", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext()) }
    for _ in 0..<100 {
        if await slowApproval.started { break }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    let started = await slowApproval.started
    waiting.cancel()
    var waitingCancelled = false
    do { _ = try await waiting.value } catch is CancellationError { waitingCancelled = true } catch {}
    let effectsAfterCancel = await loopEffects.count
    let lookup = LookupInvoker()
    let lookupModel = LoopModel([OllamaMessage(role: "assistant", content: "Telegram установлен."),
                                 OllamaMessage(role: "assistant", content: "Telegram установлен.")])
    let lookupResult = try? await ToolLoop(model: lookupModel, runner: lookup, registry: .builtins,
                                           plan: { _ in ["find_apps"] })
        .run(text: "Установлен ли «Телеграмм»?", history: ConversationHistory(),
             settings: ModelSettings(), context: ToolContext())
    let lookupNames = await lookup.names
    let lookupReceived = await lookupModel.received
    let forcedLookup = lookupNames == ["find_apps"] && lookupResult?.reply == "Telegram установлен."
        && lookupReceived.count == 2
        && lookupReceived[1].contains { $0.role == "tool" && $0.toolName == "find_apps" }
    let once = OnceFailInvoker()
    let onceModel = LoopModel([call("loop_read"), call("loop_read"),
                               OllamaMessage(role: "assistant", content: "Готово")])
    let onceResult = try? await ToolLoop(model: onceModel, runner: once, registry: registry, plan: testPlan)
        .run(text: "прочитай", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext())
    let onceCount = await once.count
    let onceReceived = await onceModel.received
    let correctiveRetry = onceCount == 2 && onceResult?.reply == "Готово"
        && onceReceived.count == 3
        && onceReceived[1].contains { $0.role == "tool" && $0.content.contains("Ошибка выполнения") }
    return [
        ("cancel during model tool approval prevents execution", started && waitingCancelled && effectsAfterCancel == 0),
        ("model read tool uses shared runner and receives output", readWorked),
        ("denied model write performs no action and reports refusal", denied),
        ("unknown model tool is rejected without execution", unknown),
        ("one unavailable call is replanned and the result is kept", replanned),
        ("one read-only expansion does not widen write or shell", readExpanded),
        ("repeated model tool calls are bounded", limited),
        ("consecutive tool failures stop the loop", failureStopped),
        ("partial failure keeps completed steps and failure reason", noFalseSuccess),
        ("successful create clears an earlier read failure into diagnostics", createAfterReadHonest),
        ("false success claim without a tool is rejected", falseClaimRejected),
        ("compound site and process results are both kept", compoundKept),
        ("cancellation after a completed step is not an error", cancellationKept),
        ("choice after a completed step keeps results and the card", choiceKept),
        ("choice resumes remaining steps without replaying completed work", resumedAfterChoice),
        ("suggested application choice resumes the tool loop", appResumed),
        ("semantic suggestion after completed steps resumes the tool loop", semanticResumed),
        ("nonzero shell exit cannot be reported as success", shellFailure),
        ("Obsidian dispatch does not claim observed window", dispatchAccurate),
        ("invented website URL is blocked", guessBlocked),
        ("model suggested application requires user choice", proposalShown),
        ("unknown application triggers semantic suggestion and user choice", semanticChoice),
        ("tool loop respects cancellation", cancelled),
        ("installed question forces find_apps instead of memory answer", forcedLookup),
        ("one failed tool call gets one corrective retry with error text", correctiveRetry),
    ]
}

func thinkingRetryChecks() async -> [(String, Bool)] {
    let registry = ToolRegistry(Array(ToolRegistry.builtins.tools.values) + [RegisteredTool(LoopWrite.self)])
    let approval = LoopApproval(true)
    let runner = ToolRunner(registry: registry, approver: approval, audit: LoopAudit())
    var settings = ModelSettings()
    settings.name = "custom-thinker"
    settings.thinkingMode = .always
    settings.capabilities = ModelCapabilities(model: settings.name, isKnown: true, thinking: true,
                                              vision: false, audio: false, tools: true,
                                              contextTokens: nil, version: "test")

    let before = await loopEffects.count
    let actionModel = LoopModel([call("loop_write"), thinkingOnly(), OllamaMessage(role: "assistant", content: "Готово")])
    let actionResult = try? await ToolLoop(model: actionModel, runner: runner, registry: registry, plan: testPlan)
        .run(text: "запиши", history: ConversationHistory(), settings: settings, context: ToolContext())
    let actionReceived = await actionModel.received
    let actionTools = await actionModel.receivedTools
    let actionSettings = await actionModel.receivedSettings
    let after = await loopEffects.count
    let actionRetry = actionResult?.reply == "Готово" && actionReceived.count == 3 && after == before + 1
        && actionTools.last?.isEmpty == true
        && actionSettings.last?.think == false
        && actionReceived.last?.first?.content.contains("Напиши финальный ответ") == true
        && actionResult?.turn.contains { ($0.thinking ?? "").contains("размышление") } == false
        && actionResult?.recoveries == 1

    let failBefore = await loopEffects.count
    let failModel = LoopModel([call("loop_write"), thinkingOnly(), thinkingOnly()])
    var partial: PartialExecutionError?
    do {
        _ = try await ToolLoop(model: failModel, runner: runner, registry: registry, plan: testPlan)
            .run(text: "запиши", history: ConversationHistory(), settings: settings, context: ToolContext())
    } catch let error as PartialExecutionError {
        partial = error
    } catch {}
    let failReceived = await failModel.received
    let failAfter = await loopEffects.count
    let oneRetry = partial != nil && failReceived.count == 3 && failAfter == failBefore + 1
        && partial?.completed.contains { $0.hasPrefix("loop_write") } == true

    let chatModel = LoopModel([thinkingOnly(), OllamaMessage(role: "assistant", content: "Ответ")])
    let chatResult = try? await ToolLoop(model: chatModel, runner: runner, registry: registry, plan: testPlan)
        .run(text: "привет", history: ConversationHistory(), settings: settings, context: ToolContext())
    let chatReceived = await chatModel.received
    let chatSettings = await chatModel.receivedSettings
    let chatRetry = chatResult?.reply == "Ответ" && chatReceived.count == 2
        && chatSettings.last?.think == false
        && chatReceived.last?.first?.content.contains("Напиши финальный ответ") == true
        && chatResult?.turn.count == 2
        && chatResult?.turn.contains { ($0.thinking ?? "").contains("размышление") } == false
        && chatResult?.recoveries == 1

    let chatFailModel = LoopModel([thinkingOnly(), thinkingOnly()])
    var chatFailed = false
    do {
        _ = try await ToolLoop(model: chatFailModel, runner: runner, registry: registry, plan: testPlan)
            .run(text: "привет", history: ConversationHistory(), settings: settings, context: ToolContext())
    } catch ToolLoopError.invalidModelReply {
        chatFailed = true
    } catch {}
    let chatFailReceived = await chatFailModel.received
    let chatOneRetry = chatFailed && chatFailReceived.count == 2

    let systemModel = LoopModel([call("system_stats"), thinkingOnly(), thinkingOnly()])
    let systemResult = try? await ToolLoop(model: systemModel, runner: SystemStatsInvoker(), registry: .builtins,
                                           plan: { _ in ["system_stats"] })
        .run(text: "покажи нагрузку", history: ConversationHistory(), settings: settings, context: ToolContext())
    let systemReceived = await systemModel.received
    let systemFallback = systemResult?.reply.contains("CPU:") == true
        && systemResult?.reply.contains("RAM:") == true && systemReceived.count == 3

    let timeoutBefore = await loopEffects.count
    let timeoutModel = ScriptedLoopModel([.reply(call("loop_write")), .failure(.timeout)])
    var timeoutPartial: PartialExecutionError?
    do {
        _ = try await ToolLoop(model: timeoutModel, runner: runner, registry: registry, plan: testPlan)
            .run(text: "запиши", history: ConversationHistory(), settings: settings, context: ToolContext())
    } catch let error as PartialExecutionError { timeoutPartial = error } catch {}
    let timeoutReceived = await timeoutModel.received
    let timeoutAfter = await loopEffects.count
    let timeoutHonest = timeoutPartial?.completed.contains { $0.hasPrefix("loop_write") } == true
        && timeoutPartial?.reason.contains("Ollama") == true
        && timeoutAfter == timeoutBefore + 1 && timeoutReceived.count == 2

    let chatTimeoutModel = ScriptedLoopModel([.failure(.timeout)])
    var chatTimeout = false
    do {
        _ = try await ToolLoop(model: chatTimeoutModel, runner: runner, registry: registry, plan: testPlan)
            .run(text: "привет", history: ConversationHistory(), settings: settings, context: ToolContext())
    } catch OllamaError.timeout { chatTimeout = true } catch {}
    let chatTimeoutReceived = await chatTimeoutModel.received
    let chatTimeoutHonest = chatTimeout && chatTimeoutReceived.count == 1

    let reference = CharacterDialogueExample(
        user: "вопрос",
        assistant: "Смотри как неоновые огни сияют над нашим городом сегодня вечером",
        technique: "Создай яркий образ города"
    )
    let copied = "Смотри, как неоновые огни сияют над нашим городом сегодня вечером!"
    let overlapModel = ScriptedLoopModel([
        .reply(OllamaMessage(role: "assistant", content: "обрезано", truncated: true, doneReason: "length")),
        .reply(OllamaMessage(role: "assistant", content: copied)),
    ])
    var overlapRejected = false
    do {
        _ = try await ToolLoop(model: overlapModel, runner: runner, registry: registry, plan: testPlan)
            .run(text: "привет", history: ConversationHistory(), settings: settings,
                 context: ToolContext(), dialogueExamples: [reference])
    } catch ToolLoopError.repeatedDialogueExample { overlapRejected = true } catch {}
    let overlapReceived = await overlapModel.received
    let oneRecoveryAcrossReasons = overlapRejected && overlapReceived.count == 2

    return [
        ("thinking-only action retries once and keeps one side effect", actionRetry),
        ("thinking-only action never executes tools twice", oneRetry),
        ("thinking-only chat retries once with think off", chatRetry),
        ("second thinking-only chat answer is a typed failure", chatOneRetry),
        ("system stats fall back to formatted local result", systemFallback),
        ("timeout after an effect keeps completed steps and one side effect", timeoutHonest),
        ("chat timeout is one honest failed request", chatTimeoutHonest),
        ("truncation and overlap share one recovery budget", oneRecoveryAcrossReasons),
    ]
}
