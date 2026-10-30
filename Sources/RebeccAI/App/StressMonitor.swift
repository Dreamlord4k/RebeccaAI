import Foundation
import RebeccAICore

@MainActor
final class StressMonitor {
    var onUpdate: ((StressState, StressInput) -> Void)?
    private var task: Task<Void, Never>?
    private var pressureSource: (any DispatchSourceMemoryPressure)?
    private var memoryPressure: Double?

    func start() {
        guard task == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            MainActor.assumeIsolated {
                guard let self, let event = source?.data else { return }
                if event.contains(.critical) { self.memoryPressure = 0.6 }
                else if event.contains(.warning) { self.memoryPressure = 0.35 }
                else if event.contains(.normal) { self.memoryPressure = 0 }
            }
        }
        pressureSource = source
        source.activate()
        task = Task { [weak self] in
            var sampler = StressSampler()
            var tracker = StressTracker()
            while !Task.isCancelled {
                let now = ProcessInfo.processInfo.systemUptime
                let (input, interval) = sampler.sample(now: now, memoryPressure: self?.memoryPressure)
                let state = tracker.update(input, now: now, interval: interval)
                self?.onUpdate?(state, input)
                do { try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000)) }
                catch { break }
            }
        }
    }
    func stop() { task?.cancel(); task = nil; pressureSource?.cancel(); pressureSource = nil; memoryPressure = nil }
}
