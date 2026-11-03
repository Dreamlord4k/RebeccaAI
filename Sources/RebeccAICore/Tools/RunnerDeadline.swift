import Foundation

/// Resolves an invocation exactly once while a non-cooperative operation may
/// continue holding the invocation gate until its side effects have finished.
actor RunnerDeadline<Value: Sendable> {
    private var result: Result<Value, any Error>?
    private var continuation: CheckedContinuation<Value, any Error>?

    func wait() async throws -> Value {
        if let result { return try result.get() }
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }

    func finish(_ value: Result<Value, any Error>) -> Bool {
        guard result == nil else { return false }
        result = value
        continuation?.resume(with: value)
        continuation = nil
        return true
    }
}
