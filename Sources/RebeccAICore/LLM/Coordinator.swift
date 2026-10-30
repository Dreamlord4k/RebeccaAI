import Foundation

public protocol OllamaUnloading: Sendable {
    func unload(model: String) async throws
}
extension OllamaClient: OllamaUnloading {}

public enum CoordinatorError: Error, LocalizedError, Sendable {
    case busy
    public var errorDescription: String? { "Дождитесь завершения текущего запроса." }
}

public actor OllamaCoordinator {
    public typealias Sleep = @Sendable (Int) async throws -> Void
    private let model: any OllamaUnloading
    private let sleep: Sleep
    private var active = false
    private var idleTask: Task<Void, Never>?
    private var unloadTask: Task<Void, Never>?
    private var generation = 0
    private var lastModel: String?

    public init(model: any OllamaUnloading, sleep: @escaping Sleep = { seconds in
        try await Task.sleep(for: .seconds(seconds))
    }) {
        self.model = model
        self.sleep = sleep
    }

    public func run<T: Sendable>(settings: ModelSettings,
                                 operation: @Sendable () async throws -> T) async throws -> T {
        guard !active else { throw CoordinatorError.busy }
        active = true
        generation += 1
        idleTask?.cancel()
        idleTask = nil
        let previousUnload = unloadTask
        defer {
            active = false
            lastModel = settings.name
            scheduleUnload(model: settings.name, seconds: settings.idleSeconds)
        }
        await previousUnload?.value
        try Task.checkCancellation()
        return try await operation()
    }

    public func unloadNow() async throws {
        guard !active else { throw CoordinatorError.busy }
        generation += 1
        idleTask?.cancel()
        idleTask = nil
        active = true
        defer { active = false }
        await unloadTask?.value
        guard let name = lastModel else { return }
        try Task.checkCancellation()
        try await model.unload(model: name)
        lastModel = nil
    }

    private func scheduleUnload(model name: String, seconds: Int) {
        let current = generation
        let sleeper = sleep
        idleTask = Task { [weak self] in
            do { try await sleeper(seconds); try Task.checkCancellation() }
            catch { return }
            await self?.unloadIfIdle(name: name, generation: current)
        }
    }

    private func unloadIfIdle(name: String, generation current: Int) {
        guard !active, generation == current else { return }
        let model = self.model
        let task = Task { try? await model.unload(model: name) }
        unloadTask = Task { _ = await task.value }
    }
}
