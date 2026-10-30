import Foundation
import RebeccAICore

@MainActor
final class StressMonitor {
    var onUpdate: ((StressState, StressInput, Bool?) -> Void)?
    private var task: Task<Void, Never>?
    var energySaving = true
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
            var previousSample: TimeInterval?
            var previousInterval: TimeInterval = 5
            while !Task.isCancelled {
                let now = ProcessInfo.processInfo.systemUptime
                if let previousSample, EnergyPolicy.needsReset(elapsed: now - previousSample, interval: previousInterval) {
                    sampler = StressSampler(); tracker = StressTracker()
                }
                let (input, interval, onBattery) = sampler.sample(now: now, memoryPressure: self?.memoryPressure, energySaving: self?.energySaving ?? true)
                previousSample = now; previousInterval = interval
                let state = tracker.update(input, now: now, interval: interval)
                self?.onUpdate?(state, input, onBattery)
                do { try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000)) }
                catch { break }
            }
        }
    }
    func stop() { task?.cancel(); task = nil; pressureSource?.cancel(); pressureSource = nil; memoryPressure = nil }
}
