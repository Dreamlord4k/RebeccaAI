import Foundation
import RebeccAICore

/// App-side timer and persistence for F1. Policy is pure Core code; this
/// adapter only supplies the monotonic clock and the current UI activity.
@MainActor
final class FactRuntime {
    private let catalog: AmbientFactCatalog
    private let history: AmbientFactHistoryStore
    private var policy: AmbientFactPolicy
    private let context: @MainActor () -> AmbientFactContext
    private let present: @MainActor (AmbientFact) -> Bool
    private var task: Task<Void, Never>?
    private var started = false
    private let tickSeconds: UInt64 = 30

    init(catalog: AmbientFactCatalog, historyFile: URL,
         context: @escaping @MainActor () -> AmbientFactContext,
         present: @escaping @MainActor (AmbientFact) -> Bool) {
        self.catalog = catalog
        self.history = AmbientFactHistoryStore(file: historyFile)
        let saved = history.load()
        self.policy = AmbientFactPolicy(
            recentIDs: saved.recentIDs,
            shownIDs: saved.shownIDs,
            intervals: Self.manualIntervals()
        )
        self.context = context
        self.present = present
    }

    var factCount: Int { catalog.count }

    func fact(id: String) -> AmbientFact? { catalog.fact(id: id) }

    func start() {
        guard !started, catalog.count > 0 else { return }
        started = true
        tick()
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.tickSeconds ?? 30))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        started = false
    }

    /// Wake is not a replay: the next fact is scheduled from now.
    func didWake() {
        guard started else { return }
        policy.didWake(now: ProcessInfo.processInfo.systemUptime,
                       liveliness: context().liveliness)
    }

    func refresh() {
        guard started else { return }
        tick()
    }

    func recordPresented(_ id: String) {
        policy.recordShown(id)
        try? history.save(recentIDs: policy.recent, shownIDs: Array(policy.shown))
    }

    private func tick() {
        guard started else { return }
        let state = context()
        guard let fact = policy.advance(now: ProcessInfo.processInfo.systemUptime,
                                        context: state, catalog: catalog) else { return }
        _ = present(fact)
    }

    /// Manual-check seam only, matching the existing bubble timer override.
    /// Normal runs always use the fixed F1 intervals.
    private static func manualIntervals() -> [Int: TimeInterval]? {
        guard let raw = ProcessInfo.processInfo.environment["REBECCAI_FACT_SECONDS"],
              let seconds = Double(raw), seconds.isFinite, seconds > 0 else { return nil }
        return [1: seconds, 2: seconds, 3: seconds, 4: seconds]
    }
}
