import Foundation

/// Prevents memory content and arbitrary error text from reaching ordinary tool logs.
public actor MemoryAudit: ToolAudit {
    private let downstream: any ToolAudit
    private var memoryCalls: Set<UUID> = []

    public init(downstream: any ToolAudit) { self.downstream = downstream }

    public func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {
        guard name.hasPrefix("memory_") else {
            try await downstream.begin(id: id, name: name, source: source, arguments: arguments)
            return
        }
        var safe: [String: ToolValue] = [:]
        if case let .string(value)? = arguments["id"], let parsed = UUID(uuidString: value) {
            safe["id"] = .string(parsed.uuidString)
        }
        memoryCalls.insert(id)
        do { try await downstream.begin(id: id, name: name, source: source, arguments: safe) }
        catch { memoryCalls.remove(id); throw error }
    }

    public func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {
        guard memoryCalls.remove(id) != nil else {
            try await downstream.finish(id: id, result: result)
            return
        }
        switch result {
        case .success:
            try await downstream.finish(id: id, result: .success(.null))
        case .failure:
            try await downstream.finish(id: id, result: .failure(MemoryAuditFailure()))
        }
    }
}

private struct MemoryAuditFailure: LocalizedError {
    var errorDescription: String? { "Memory operation failed." }
}
