import Foundation

public enum ToolSource: String, Sendable { case ui, text, llm, userSelection }
public enum ToolRunnerError: Error, LocalizedError, Equatable, Sendable {
    case unknownTool, invalidArguments(String), missingPreview, denied, timeout, queueFull
    public var errorDescription: String? {
        switch self {
        case .unknownTool: "Инструмент не найден."
        case .invalidArguments(let field): "Недопустимый параметр: \(field)."
        case .missingPreview: "Не удалось подготовить описание действия."
        case .denied: "Действие отменено пользователем."
        case .timeout: "Время ожидания действия истекло; оно могло частично выполниться."
        case .queueFull: "Очередь действий переполнена."
        }
    }
}

public struct ApprovalRequest: Sendable {
    public let id: UUID
    public let name: String
    public let risk: ToolRisk
    public let arguments: [String: ToolValue]
    public let preview: String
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
                timeoutNanoseconds: UInt64 = 120_000_000_000, queueLimit: Int = 10,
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
            try await gate.acquire()
            do {
                try Task.checkCancellation()
                let result = try await perform(name: name, arguments: arguments, source: source, context: context)
                await gate.release()
                outcome = .success(result)
            } catch {
                await gate.release()
                throw error
            }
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

    private func perform(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        guard let tool = registry.tools[name] else { throw ToolRunnerError.unknownTool }
        let validated: ToolArguments
        do { validated = try tool.definition.validate(arguments) }
        catch let error as ToolValidationError { throw ToolRunnerError.invalidArguments(error.field) }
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
                                          arguments: validated.values, preview: preview)
            let modelActions: Set<String> = ["open_file", "reveal_in_finder", "open_app", "open_url",
                                             "youtube_search", "obsidian_open", "open_site", "open_app_named", "write_txt", "write_text", "create_directory"]
            let directModelAction = source == .llm && tool.definition.risk == .write && modelActions.contains(name)
            let selectedApplication = source == .userSelection && name == "open_app_choice"
            let approved = (bypass || directModelAction || selectedApplication) ? true : try await withTimeout { try await approver.approve(request) }
            try Task.checkCancellation()
            guard approved else { throw ToolRunnerError.denied }
        }
        try Task.checkCancellation()
        return try await withTimeout { try await action.execute() }
    }

    private func withTimeout<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: timeoutNanoseconds)
                throw ToolRunnerError.timeout
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }
}
