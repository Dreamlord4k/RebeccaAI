import Dispatch
import Foundation

public enum ToolSource: String, Sendable, Hashable { case ui, llm, userSelection, historySelection }
public enum ToolRunnerError: Error, LocalizedError, Equatable, Sendable {
    case unknownTool, invalidArguments(String), missingPreview, denied, timeout, queueFull, busy, unrequestedWrite(String), unrequestedEffect(String)
    public var errorDescription: String? {
        switch self {
        case .unknownTool: "Инструмент не найден."
        case .invalidArguments(let field): "Недопустимый параметр: \(field)."
        case .missingPreview: "Не удалось подготовить описание действия."
        case .denied: "Действие отменено пользователем."
        case .timeout: "Время ожидания действия истекло; оно могло частично выполниться."
        case .queueFull: "Очередь действий переполнена."
        case .busy: "Дождитесь завершения текущего действия."
        case .unrequestedWrite(let path): "Запись по пути \(path) не разрешена текущим запросом. Уточните путь или попросите запись явно."
        case .unrequestedEffect(let name): "Действие \(name) или его цель не подтверждены текущим запросом. Уточните, что выполнить."
        }
    }
}

public struct ApprovalRequest: Sendable {
    public let id: UUID
    public let name: String
    public let risk: ToolRisk
    public let arguments: [String: ToolValue]
    public let preview: String
    public let source: ToolSource
    public let resultOrigins: [ToolResultOrigin]

    public init(id: UUID, name: String, risk: ToolRisk, arguments: [String: ToolValue],
                preview: String, source: ToolSource, resultOrigins: [ToolResultOrigin] = []) {
        self.id = id; self.name = name; self.risk = risk; self.arguments = arguments
        self.preview = preview; self.source = source; self.resultOrigins = resultOrigins
    }
}

public protocol ToolApprover: Sendable {
    func approve(_ request: ApprovalRequest) async throws -> Bool
}

public protocol ToolAudit: Sendable {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws
}

public struct ToolRunner: Sendable {
    private let registry: ToolRegistry
    private let approver: any ToolApprover
    private let audit: any ToolAudit
    private let gate: InvocationGate
    private let timeoutNanoseconds: UInt64
    private let auditFailure: @Sendable (Bool, String) async -> Void

    public init(registry: ToolRegistry, approver: any ToolApprover, audit: any ToolAudit,
                timeoutNanoseconds: UInt64 = AgentLimits.defaultTimeoutNanoseconds, queueLimit: Int = AgentLimits.defaultQueueLimit,
                auditFailure: @escaping @Sendable (Bool, String) async -> Void = { _, message in
                    NSLog("Tool audit finalization failed: %@", message)
                }) {
        self.registry = registry; self.approver = approver; self.audit = audit
        self.timeoutNanoseconds = timeoutNanoseconds; self.gate = InvocationGate(limit: max(0, queueLimit))
        self.auditFailure = auditFailure
    }

    public func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                       context: ToolContext = ToolContext()) async throws -> ToolValue {
        let id = UUID()
        try await audit.begin(id: id, name: name, source: source, arguments: arguments)
        let outcome: Result<ToolValue, any Error>
        do {
            let lease = try await gate.acquire()
            do { try Task.checkCancellation() } catch {
                await gate.release(lease)
                throw error
            }
            let result = try await performWithDeadline(name: name, arguments: arguments, source: source, context: context, lease: lease)
            outcome = .success(result)
        } catch {
            outcome = .failure(error)
        }
        do { try await audit.finish(id: id, result: outcome) }
        catch {
            let succeeded: Bool
            switch outcome { case .success: succeeded = true; case .failure: succeeded = false }
            await auditFailure(succeeded, error.localizedDescription)
        }
        return try outcome.get()
    }

    private func performWithDeadline(name: String, arguments: [String: ToolValue], source: ToolSource,
                                     context: ToolContext, lease: UUID) async throws -> ToolValue {
        let seconds = context.toolTimeoutSeconds
        let timeout = seconds.flatMap { AgentLimits.timeoutRange.contains($0) ? UInt64($0) * 1_000_000_000 : nil } ?? timeoutNanoseconds
        let race = RunnerDeadline<ToolValue>()
        let operation = Task {
            let result: Result<ToolValue, any Error>
            do { result = .success(try await perform(name: name, arguments: arguments, source: source, context: context)) }
            catch { result = .failure(error) }
            await gate.release(lease)
            _ = await race.finish(result)
        }
        return try await withTaskCancellationHandler {
            let timer = Task {
                do { try await Task.sleep(nanoseconds: timeout) } catch { return }
                await gate.quarantine(lease)
                if await race.finish(.failure(ToolRunnerError.timeout)) { operation.cancel() }
            }
            defer { timer.cancel() }
            return try await race.wait()
        } onCancel: {
            operation.cancel()
            Task {
                await gate.quarantine(lease)
                _ = await race.finish(.failure(CancellationError()))
            }
        }
    }

    private func perform(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        if let seconds = context.toolTimeoutSeconds, !AgentLimits.timeoutRange.contains(seconds) {
            throw ToolRunnerError.invalidArguments("toolTimeoutSeconds")
        }
        let timeout = context.toolTimeoutSeconds.map { UInt64($0) * 1_000_000_000 } ?? timeoutNanoseconds
        let deadline = DispatchTime.now().uptimeNanoseconds + timeout
        guard let tool = registry.tools[name] else { throw ToolRunnerError.unknownTool }
        let normalized = tool.normalize(arguments)
        let validated: ToolArguments
        do { validated = try tool.definition.validate(normalized) }
        catch let error as ToolValidationError { throw ToolRunnerError.invalidArguments(error.field) }
        if let target = tool.definition.requiredWriteTarget, source == .llm {
            guard let scope = context.writeScope, case let .string(path)? = validated.values["path"] else {
                throw ToolRunnerError.unrequestedWrite("<нет пути>")
            }
            let permitted = target == .file ? scope.permitsFile(path) : scope.permitsDirectory(path)
            guard permitted else { throw ToolRunnerError.unrequestedWrite(path) }
        }
        let authority = ToolAuthorization.decide(definition: tool.definition, arguments: validated, source: source, context: context)
        guard authority != .deny else { throw ToolRunnerError.unrequestedEffect(name) }
        let action = try tool.prepare(validated, context)
        if tool.definition.risk != .read {
            if tool.definition.risk == .shell {
                guard case let .string(explanation)? = validated.values["explanation"],
                      !explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw ToolRunnerError.invalidArguments("explanation")
                }
            }
            guard let preview = action.preview,
                  !preview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ToolRunnerError.missingPreview
            }
            let bypass = name == "run_shell" && context.allowReadOnlyShell && {
                guard case let .string(command)? = validated.values["command"] else { return false }
                return ShellPolicy.parse(command) != nil
            }()
            let request = ApprovalRequest(id: UUID(), name: name, risk: tool.definition.risk,
                                          arguments: validated.values, preview: preview, source: source,
                                          resultOrigins: source == .llm ? context.resultOrigins : [])
            let automatic = authority != .confirm && tool.definition.risk == .write && tool.definition.automaticApprovalSources.contains(source)
            let approved = (bypass || automatic) ? true : try await withTimeout(remaining(deadline)) { try await approver.approve(request) }
            try Task.checkCancellation()
            guard approved else { throw ToolRunnerError.denied }
        }
        try Task.checkCancellation()
        return try await withTimeout(remaining(deadline)) { try await action.execute() }
    }

    private func remaining(_ deadline: UInt64) throws -> UInt64 {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now < deadline else { throw ToolRunnerError.timeout }
        return deadline - now
    }

    private func withTimeout<T: Sendable>(_ timeout: UInt64, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: timeout)
                throw ToolRunnerError.timeout
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }
}
