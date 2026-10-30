import Foundation
import RebeccAICore

func stressChecks() -> [(String, Bool)] {
    func sample(_ cpu: Double?, at time: Double) -> StressInput {
        StressInput(cpuPercent: cpu, memoryPressure: nil, swapBytesPerSecond: nil, thermal: .unknown, sampledAt: time)
    }
    let empty = StressInput(cpuPercent: nil, memoryPressure: nil, swapBytesPerSecond: nil, thermal: .unknown, sampledAt: 0)
    let weighted = StressInput(cpuPercent: 100, memoryPressure: 0.6, swapBytesPerSecond: 0, thermal: .nominal, sampledAt: 0)
    let unavailable = StressTracker.score(empty) == nil
    let normalized = abs((StressTracker.score(weighted) ?? 0) - 0.70) < 0.000001
    var tracker = StressTracker()
    let first = tracker.update(sample(85, at: 0), now: 0, interval: 5)
    let brief = tracker.update(sample(85, at: 9), now: 9, interval: 5)
    let rise = tracker.update(sample(85, at: 10), now: 10, interval: 5)
    _ = tracker.update(sample(85, at: 20), now: 20, interval: 5)
    let second = tracker.update(sample(85, at: 30), now: 30, interval: 5)
    let stale = tracker.update(empty, now: 100, interval: 5)
    let restored = tracker.update(sample(0, at: 101), now: 101, interval: 5)
    _ = tracker.update(sample(0, at: 201), now: 201, interval: 20)
    let lower = tracker.update(sample(0, at: 221), now: 221, interval: 20)
    let invalid = StressTracker.score(sample(.nan, at: 0)) == nil
    let noActivity = StressInput(cpuPercent: 0, memoryPressure: nil, swapBytesPerSecond: 0, thermal: .nominal, sampledAt: 0)
    let intenseSwap = StressInput(cpuPercent: 0, memoryPressure: nil, swapBytesPerSecond: 16 * 1024 * 1024, thermal: .nominal, sampledAt: 0)
    let swapSignal = StressTracker.score(noActivity) == 0 && (StressTracker.score(intenseSwap) ?? 0) > 0
    let memoryWarning = StressInput(cpuPercent: 0, memoryPressure: 0.35, swapBytesPerSecond: 0, thermal: .nominal, sampledAt: 0)
    let memoryCritical = StressInput(cpuPercent: 0, memoryPressure: 0.6, swapBytesPerSecond: 0, thermal: .nominal, sampledAt: 0)
    let thermalCritical = StressInput(cpuPercent: 0, memoryPressure: 0, swapBytesPerSecond: 0, thermal: .critical, sampledAt: 0)
    var warningTracker = StressTracker()
    for t in [0.0, 10.0, 20.0] {
        _ = warningTracker.update(StressInput(cpuPercent: 0, memoryPressure: 0.35, swapBytesPerSecond: 0, thermal: .nominal, sampledAt: t), now: t, interval: 5)
    }
    let persistentWarning = warningTracker.update(StressInput(cpuPercent: 0, memoryPressure: 0.35, swapBytesPerSecond: 0, thermal: .nominal, sampledAt: 30), now: 30, interval: 5)
    func criticalInput(cpu: Double?, memory: Int64?, time: Double) -> StressInput {
        StressInput(cpuPercent: cpu, memoryPressure: 0, swapBytesPerSecond: 0, thermal: .nominal, sampledAt: time, memoryUsedBytes: memory)
    }
    var cpuTracker = StressTracker(), memoryTracker = StressTracker(), boundaryTracker = StressTracker(), isolatedMemoryTracker = StressTracker(), gapTracker = StressTracker()
    _ = cpuTracker.update(criticalInput(cpu: 90, memory: nil, time: 0), now: 0, interval: 5)
    let cpuBefore = cpuTracker.update(criticalInput(cpu: 90, memory: nil, time: 5), now: 5, interval: 5)
    let cpuAfter = cpuTracker.update(criticalInput(cpu: 90, memory: nil, time: 10), now: 10, interval: 5)
    let thirty = Int64(30) * 1024 * 1024 * 1024
    _ = memoryTracker.update(criticalInput(cpu: 5, memory: thirty + 1, time: 0), now: 0, interval: 5)
    let memoryAfter = memoryTracker.update(criticalInput(cpu: 5, memory: thirty + 1, time: 10), now: 10, interval: 5)
    _ = boundaryTracker.update(criticalInput(cpu: 89, memory: thirty, time: 0), now: 0, interval: 5)
    let boundary = boundaryTracker.update(criticalInput(cpu: 89, memory: thirty, time: 10), now: 10, interval: 5)
    let onlyMemory = StressInput(cpuPercent: nil, memoryPressure: nil, swapBytesPerSecond: nil, thermal: .unknown, sampledAt: 0, memoryUsedBytes: thirty + 1)
    _ = isolatedMemoryTracker.update(onlyMemory, now: 0, interval: 5)
    let onlyMemoryNext = StressInput(cpuPercent: nil, memoryPressure: nil, swapBytesPerSecond: nil, thermal: .unknown, sampledAt: 10, memoryUsedBytes: thirty + 1)
    let onlyMemoryResult = isolatedMemoryTracker.update(onlyMemoryNext, now: 10, interval: 5)
    _ = gapTracker.update(criticalInput(cpu: 95, memory: nil, time: 0), now: 0, interval: 5)
    let afterGap = gapTracker.update(criticalInput(cpu: 95, memory: nil, time: 30), now: 30, interval: 5)
    return [
        ("missing samples do not count as sustained high load", afterGap.level < 4),
        ("memory threshold works when other readings are unavailable", onlyMemoryResult.level == 4 && !onlyMemoryResult.stale),
        ("90 percent CPU reaches level four after sustained load", cpuBefore.level < 4 && cpuAfter.level == 4),
        ("memory above 30 GiB reaches level four; boundary does not", memoryAfter.level == 4 && boundary.level < 4),
        ("CPU 70 and 80 percent contribute to elevated stress", (StressTracker.score(criticalInput(cpu: 70, memory: nil, time: 0)) ?? 0) >= 0.44 && (StressTracker.score(criticalInput(cpu: 80, memory: nil, time: 0)) ?? 0) >= 0.64),
        ("persistent memory warning reaches level two", persistentWarning.level == 2),
        ("stress weights exclude unavailable signals", unavailable && normalized && invalid),
        ("inactive swap does not raise stress; active swap contributes", swapSignal),
        ("memory and thermal warnings cannot be hidden by quiet metrics", (StressTracker.score(memoryWarning) ?? 0) >= 0.43 && (StressTracker.score(memoryCritical) ?? 0) >= 0.63 && (StressTracker.score(thermalCritical) ?? 0) >= 0.63),
        ("memory pressure sysctl flags map normal, warning and critical", MemoryPressureReading.normalized(kernelLevel: 1) == 0 && MemoryPressureReading.normalized(kernelLevel: 2) == 0.35 && MemoryPressureReading.normalized(kernelLevel: 4) == 0.6 && MemoryPressureReading.normalized(kernelLevel: 3) == nil),
        ("swap activity uses rate and rejects invalid counters", SwapActivity.bytesPerSecond(previousPages: 100, currentPages: 110, pageSize: 4096, elapsed: 5) == 8192 && SwapActivity.bytesPerSecond(previousPages: 10, currentPages: 2, pageSize: 4096, elapsed: 5) == nil && SwapActivity.bytesPerSecond(previousPages: 0, currentPages: 1, pageSize: 4096, elapsed: 0) == nil),
        ("stress rise requires ten seconds and advances one level", first.level == 0 && brief.level == 0 && rise.level == 1 && second.level == 2),
        ("stale measurements freeze stress level", stale.stale && stale.level == 2 && !restored.stale),
        ("stress declines after smoothing and hysteresis", lower.level == 1),
    ]
}
