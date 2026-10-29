import Foundation
import RebeccAICore

func stressChecks() -> [(String, Bool)] {
    func sample(_ cpu: Double?, at time: Double) -> StressInput {
        StressInput(cpuPercent: cpu, memoryPressure: nil, swapBytes: nil, thermal: .unknown, sampledAt: time)
    }
    let empty = StressInput(cpuPercent: nil, memoryPressure: nil, swapBytes: nil, thermal: .unknown, sampledAt: 0)
    let weighted = StressInput(cpuPercent: 100, memoryPressure: 0.6, swapBytes: 0, thermal: .nominal, sampledAt: 0)
    let unavailable = StressTracker.score(empty) == nil
    let normalized = abs((StressTracker.score(weighted) ?? 0) - 0.70) < 0.000001
    var tracker = StressTracker()
    let first = tracker.update(sample(100, at: 0), now: 0, interval: 5)
    let brief = tracker.update(sample(100, at: 9), now: 9, interval: 5)
    let rise = tracker.update(sample(100, at: 10), now: 10, interval: 5)
    _ = tracker.update(sample(100, at: 20), now: 20, interval: 5)
    let second = tracker.update(sample(100, at: 30), now: 30, interval: 5)
    let stale = tracker.update(empty, now: 100, interval: 5)
    let restored = tracker.update(sample(0, at: 101), now: 101, interval: 5)
    _ = tracker.update(sample(0, at: 201), now: 201, interval: 5)
    let lower = tracker.update(sample(0, at: 221), now: 221, interval: 5)
    let invalid = StressTracker.score(sample(.nan, at: 0)) == nil
    return [
        ("stress weights exclude unavailable signals", unavailable && normalized && invalid),
        ("stress rise requires ten seconds and advances one level", first.level == 0 && brief.level == 0 && rise.level == 1 && second.level == 2),
        ("stale measurements freeze stress level", stale.stale && stale.level == 2 && !restored.stale),
        ("stress declines after smoothing and hysteresis", lower.level == 1),
    ]
}
