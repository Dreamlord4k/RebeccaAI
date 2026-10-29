import Foundation
import RebeccAICore

@MainActor
final class StressMonitor {
    var onUpdate: ((StressState) -> Void)?
    private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            var sampler = StressSampler()
            var tracker = StressTracker()
            while !Task.isCancelled {
                let now = ProcessInfo.processInfo.systemUptime
                let (input, interval) = sampler.sample(now: now)
                let state = tracker.update(input, now: now, interval: interval)
                self?.onUpdate?(state)
                do { try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000)) }
                catch { break }
            }
        }
    }
    func stop() { task?.cancel(); task = nil }
}
