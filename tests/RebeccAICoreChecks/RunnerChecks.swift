import Foundation
import RebeccAICore

private actor RunnerProbe {
    static let shared = RunnerProbe()
    private(set) var values: [ToolValue] = []
    func record(_ value: ToolValue) { values.append(value) }
    func reset() { values = [] }
}

private enum WriteFixture: Tool {
    static let definition = ToolDefinition(name: "write_fixture", description: "Record a value.",
        fields: [ToolField(name: "value", description: "Value to record.", type: .string, minLength: 1)], risk: .write)
    static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Record the supplied value" }
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        let value = arguments.values["value"] ?? .null
        await RunnerProbe.shared.record(value)
        return value
    }
}

private enum SlowWriteFixture: Tool {
    static let definition = ToolDefinition(name: "slow_write_fixture", description: "Wait before writing.",
        fields: [], risk: .write)
    static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Slow write" }
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        await RunnerProbe.shared.record(.string("slow_started"))
        try await Task.sleep(nanoseconds: 1_000_000_000)
        return .boolean(true)
    }
}

private enum SlowFixture: Tool {
    static let definition = ToolDefinition(name: "slow_fixture", description: "Wait briefly.", fields: [], risk: .read)
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        await RunnerProbe.shared.record(.string("started"))
        try await Task.sleep(nanoseconds: 150_000_000)
        return .boolean(true)
    }
}

private enum UncooperativeFixture: Tool {
    static let definition = ToolDefinition(name: "uncooperative_fixture", description: "Simulate an uncancellable system operation.", fields: [], risk: .read)
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        await RunnerProbe.shared.record(.string("uncancellable_started"))
        await withCheckedContinuation { continuation in
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { continuation.resume() }
        }
        await RunnerProbe.shared.record(.string("uncancellable_finished"))
        return .boolean(true)
    }
}

private actor TestApprover: ToolApprover {
    var requests: [ApprovalRequest] = []
    let answer: Bool
    let delay: UInt64
    init(answer: Bool, delay: UInt64 = 0) { self.answer = answer; self.delay = delay }
    func approve(_ request: ApprovalRequest) async throws -> Bool {
        requests.append(request)
        if delay > 0 { try await Task.sleep(nanoseconds: delay) }
        return answer
    }
}

private actor TestAudit: ToolAudit {
    var begun = 0
    var finished = 0
    let fail: Bool
    let failFinish: Bool
    init(fail: Bool = false, failFinish: Bool = false) { self.fail = fail; self.failFinish = failFinish }
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {
        if fail { throw TestFailure.audit }
        begun += 1
    }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {
        if failFinish { throw TestFailure.audit }
        finished += 1
    }
}
private enum TestFailure: Error { case audit }
private actor WarningProbe {
    var succeeded: [Bool] = []
    func record(_ value: Bool) { succeeded.append(value) }
}

private func waitUntil(_ predicate: @escaping () async -> Bool) async -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + 3
    while ProcessInfo.processInfo.systemUptime < deadline {
        if await predicate() { return true }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    return false
}

func runnerChecks() async -> [(String, Bool)] {
    let registry = ToolRegistry([RegisteredTool(WriteFixture.self), RegisteredTool(SlowFixture.self), RegisteredTool(SlowWriteFixture.self), RegisteredTool(UncooperativeFixture.self)])
    let approval = TestApprover(answer: true, delay: 100_000_000)
    let audit = TestAudit()
    let runner = ToolRunner(registry: registry, approver: approval, audit: audit)
    await RunnerProbe.shared.reset()
    let original: [String: ToolValue] = ["value": .string("first")]
    let invocation = Task { try await runner.invoke(name: "write_fixture", arguments: original, source: .ui) }
    let requested = await waitUntil { await approval.requests.count == 1 }
    let beforeApproval = await RunnerProbe.shared.values.isEmpty
    var changed = original
    changed["value"] = .string("second")
    let outcome = try? await invocation.value
    let approvedArgs = await approval.requests.first?.arguments
    let recorded = await RunnerProbe.shared.values
    let secondOutcome = try? await runner.invoke(name: "write_fixture", arguments: changed, source: .ui)
    let approvalCount = await approval.requests.count

    let denied = ToolRunner(registry: registry, approver: TestApprover(answer: false), audit: TestAudit())
    await RunnerProbe.shared.reset()
    var deniedCorrectly = false
    do { _ = try await denied.invoke(name: "write_fixture", arguments: changed, source: .llm, context: ToolContext().authorizingUserRequest("Сделай действие")) }
    catch ToolRunnerError.denied { deniedCorrectly = true } catch {}
    let noneAfterDenial = await RunnerProbe.shared.values.isEmpty
    let failAudit = ToolRunner(registry: registry, approver: TestApprover(answer: true), audit: TestAudit(fail: true))
    do { _ = try await failAudit.invoke(name: "write_fixture", arguments: changed, source: .ui) } catch {}
    let noneAfterAuditFailure = await RunnerProbe.shared.values.isEmpty

    let budgetApproval = TestApprover(answer: true, delay: 1_000_000_000)
    let budgetRunner = ToolRunner(registry: registry, approver: budgetApproval,
                                  audit: TestAudit(), timeoutNanoseconds: 1_500_000_000)
    await RunnerProbe.shared.reset()
    let budgetStart = ProcessInfo.processInfo.systemUptime
    var budgetTimedOut = false
    do { _ = try await budgetRunner.invoke(name: "slow_write_fixture", arguments: [:], source: .ui) }
    catch ToolRunnerError.timeout { budgetTimedOut = true } catch {}
    let budgetElapsed = ProcessInfo.processInfo.systemUptime - budgetStart
    let executionStarted = await RunnerProbe.shared.values.contains(.string("slow_started"))
    let singleDeadline = budgetTimedOut && executionStarted && budgetElapsed < 3
    await RunnerProbe.shared.reset()

    let uncancellableRunner = ToolRunner(registry: registry, approver: TestApprover(answer: true),
                                         audit: TestAudit(), timeoutNanoseconds: 250_000_000, queueLimit: 10)
    let uncancellableTask = Task { try await uncancellableRunner.invoke(name: "uncooperative_fixture", arguments: [:], source: .ui) }
    let uncooperativeStarted = await waitUntil { await RunnerProbe.shared.values.contains(.string("uncancellable_started")) }
    let uncancellableStart = ProcessInfo.processInfo.systemUptime
    let waitingTask = Task { try await uncancellableRunner.invoke(name: "write_fixture", arguments: changed, source: .ui) }
    try? await Task.sleep(nanoseconds: 10_000_000)
    var uncancellableTimedOut = false
    do { _ = try await uncancellableTask.value }
    catch ToolRunnerError.timeout { uncancellableTimedOut = true } catch {}
    let uncancellableElapsed = ProcessInfo.processInfo.systemUptime - uncancellableStart
    var gateHeld = false
    do { _ = try await uncancellableRunner.invoke(name: "write_fixture", arguments: changed, source: .ui) }
    catch ToolRunnerError.busy { gateHeld = true } catch {}
    var waitingRejected = false
    do { _ = try await waitingTask.value } catch ToolRunnerError.busy { waitingRejected = true } catch {}
    let finishedEventually = await waitUntil { await RunnerProbe.shared.values.contains(.string("uncancellable_finished")) }
    let responsiveTimeout = uncooperativeStarted && uncancellableTimedOut && uncancellableElapsed < 1.0 && gateHeld && waitingRejected && finishedEventually
    await RunnerProbe.shared.reset()

    let timed = ToolRunner(registry: registry, approver: TestApprover(answer: true, delay: 200_000_000),
                           audit: TestAudit(), timeoutNanoseconds: 20_000_000)
    var timeout = false
    do { _ = try await timed.invoke(name: "write_fixture", arguments: changed, source: .ui) }
    catch ToolRunnerError.timeout { timeout = true } catch {}
    let noneAfterTimeout = await RunnerProbe.shared.values.isEmpty
    let slowWithConfiguredTimeout = ToolRunner(registry: registry, approver: TestApprover(answer: true),
                                               audit: TestAudit(), timeoutNanoseconds: 20_000_000)
    let configuredResult = try? await slowWithConfiguredTimeout.invoke(name: "slow_fixture", arguments: [:], source: .ui, context: ToolContext(toolTimeoutSeconds: 1))
    var invalidTimeout = false
    do { _ = try await slowWithConfiguredTimeout.invoke(name: "slow_fixture", arguments: [:], source: .ui, context: ToolContext(toolTimeoutSeconds: 0)) }
    catch ToolRunnerError.invalidArguments { invalidTimeout = true } catch {}
    await RunnerProbe.shared.reset()

    let cancelApproval = TestApprover(answer: true, delay: 200_000_000)
    let cancelDuringApproval = ToolRunner(registry: registry, approver: cancelApproval, audit: TestAudit())
    let approvalTask = Task { try await cancelDuringApproval.invoke(name: "write_fixture", arguments: changed, source: .ui) }
    let approvalStarted = await waitUntil { await cancelApproval.requests.count == 1 }
    approvalTask.cancel()
    var approvalCancelled = false
    do { _ = try await approvalTask.value } catch is CancellationError { approvalCancelled = true } catch {}
    let noneAfterCancel = await RunnerProbe.shared.values.isEmpty

    let queued = ToolRunner(registry: registry, approver: TestApprover(answer: true), audit: TestAudit(), queueLimit: 0)
    let slow = Task { try await queued.invoke(name: "slow_fixture", arguments: [:], source: .ui) }
    let started = await waitUntil { await RunnerProbe.shared.values.contains(.string("started")) }
    var overflow = false
    do { _ = try await queued.invoke(name: "write_fixture", arguments: changed, source: .ui) }
    catch ToolRunnerError.queueFull { overflow = true } catch {}
    _ = try? await slow.value
    await RunnerProbe.shared.reset()
    let cancelAudit = TestAudit()
    let cancelRunner = ToolRunner(registry: registry, approver: TestApprover(answer: true), audit: cancelAudit, queueLimit: 1)
    let occupying = Task { try await cancelRunner.invoke(name: "slow_fixture", arguments: [:], source: .ui) }
    let occupyingStarted = await waitUntil { await RunnerProbe.shared.values.contains(.string("started")) }
    let pending = Task { try await cancelRunner.invoke(name: "write_fixture", arguments: changed, source: .ui) }
    let enqueued = await waitUntil { await cancelAudit.begun == 2 }
    pending.cancel()
    let cancelled: Bool
    do { _ = try await pending.value; cancelled = false } catch is CancellationError { cancelled = true } catch { cancelled = false }
    _ = try? await occupying.value
    let cancelledValues = await RunnerProbe.shared.values
    let afterCancel = try? await cancelRunner.invoke(name: "write_fixture", arguments: changed, source: .ui)
    await RunnerProbe.shared.reset()
    let warnings = WarningProbe()
    let lateFailure = ToolRunner(registry: registry, approver: TestApprover(answer: true), audit: TestAudit(failFinish: true),
                                 auditFailure: { succeeded, _ in await warnings.record(succeeded) })
    let lateResult = try? await lateFailure.invoke(name: "write_fixture", arguments: original, source: .ui)
    let lateValues = await RunnerProbe.shared.values
    let deniedLate = ToolRunner(registry: registry, approver: TestApprover(answer: false), audit: TestAudit(failFinish: true),
                                auditFailure: { succeeded, _ in await warnings.record(succeeded) })
    var lateDenial = false
    do { _ = try await deniedLate.invoke(name: "write_fixture", arguments: original, source: .ui) }
    catch ToolRunnerError.denied { lateDenial = true } catch {}
    let reportedWarnings = await warnings.succeeded
    let begun = await audit.begun
    let finished = await audit.finished
    let logsComplete = begun == 2 && finished == 2
    let origin = ToolResultOrigin(tool: "read_text", target: "/fixture/source.txt")
    let originApproval = TestApprover(answer: false)
    let originRunner = ToolRunner(registry: registry, approver: originApproval, audit: TestAudit())
    do { _ = try await originRunner.invoke(name: "write_fixture", arguments: original, source: .llm, context: ToolContext(resultOrigins: [origin]).authorizingUserRequest("Сделай действие")) } catch {}
    let originRequest = await originApproval.requests.first
    let directApproval = TestApprover(answer: false)
    let directRunner = ToolRunner(registry: registry, approver: directApproval, audit: TestAudit())
    do { _ = try await directRunner.invoke(name: "write_fixture", arguments: original, source: .ui, context: ToolContext(resultOrigins: [origin])) } catch {}
    let directRequest = await directApproval.requests.first
    return [
        ("approval preserves model origin and excludes stale context for manual action", originRequest?.source == .llm && originRequest?.resultOrigins == [origin] && directRequest?.source == .ui && directRequest?.resultOrigins.isEmpty == true),
        ("write waits for approval and binds snapshot", requested && beforeApproval && outcome == .string("first")
            && approvedArgs == original && recorded == [.string("first")]),
        ("changed arguments require another approval", secondOutcome == .string("second") && approvalCount == 2),
        ("denied write does not run", deniedCorrectly && noneAfterDenial),
        ("audit failure prevents action", noneAfterAuditFailure),
        ("approval timeout prevents action", timeout && noneAfterTimeout),
        ("uncancellable action times out promptly and retains gate until finished", responsiveTimeout),
        ("approval and execution share one deadline", singleDeadline),
        ("tool runner uses configured timeout and rejects invalid value", configuredResult == .boolean(true) && invalidTimeout),
        ("cancelled approval prevents action", approvalStarted && approvalCancelled && noneAfterCancel),
        ("full queue rejects another call", started && overflow),
        ("queued cancellation does not execute and releases queue", occupyingStarted && enqueued && cancelled
            && cancelledValues == [.string("started")] && afterCancel == .string("second")),
        ("successful invocation is audited", logsComplete),
        ("late audit failure preserves successful action and reports warning", lateResult == .string("first") && lateValues == [.string("first")] && reportedWarnings == [true, false]),
        ("late audit failure preserves denial", lateDenial),
    ]
}
