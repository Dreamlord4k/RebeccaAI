import Foundation

actor InvocationGate {
    private var occupied: UUID?
    private var quarantined = false
    private var waiters: [(UUID, CheckedContinuation<UUID, Error>)] = []
    private let limit: Int

    init(limit: Int) { self.limit = limit }

    func acquire() async throws -> UUID {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UUID, Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()) }
                else if quarantined { continuation.resume(throwing: ToolRunnerError.busy) }
                else if occupied == nil { occupied = id; continuation.resume(returning: id) }
                else if waiters.count >= limit { continuation.resume(throwing: ToolRunnerError.queueFull) }
                else { waiters.append((id, continuation)) }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    func quarantine(_ id: UUID) {
        guard occupied == id else { return }
        quarantined = true
        let pending = waiters
        waiters.removeAll()
        for (_, continuation) in pending { continuation.resume(throwing: ToolRunnerError.busy) }
    }

    func release(_ id: UUID) {
        guard occupied == id else { return }
        quarantined = false
        if waiters.isEmpty { occupied = nil }
        else {
            let (next, continuation) = waiters.removeFirst()
            occupied = next
            continuation.resume(returning: next)
        }
    }

    private func cancel(_ id: UUID) {
        if let index = waiters.firstIndex(where: { $0.0 == id }) {
            waiters.remove(at: index).1.resume(throwing: CancellationError())
        }
    }
}
