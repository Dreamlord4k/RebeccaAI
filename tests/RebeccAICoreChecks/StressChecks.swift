import Foundation
import RebeccAICore

func stressChecks() -> [(String, Bool)] {
    func sample(_ cpu: Double?, pressure: Double? = nil, available: Int64? = nil,
                total: Int64? = nil, swap: Double? = 0, thermal: ThermalLevel = .nominal,
                at time: Double) -> StressInput {
        StressInput(cpuPercent: cpu, memoryPressure: pressure, memoryAvailableBytes: available,
                    memoryTotalBytes: total, swapBytesPerSecond: swap, thermal: thermal, sampledAt: time)
    }
    let empty = StressInput(cpuPercent: nil, memoryPressure: nil, swapBytesPerSecond: nil,
                            thermal: .unknown, sampledAt: 0)
    let unavailable = StressTracker.score(empty) == nil

    let nominal = StressInput(cpuPercent: 0, memoryPressure: 0, swapBytesPerSecond: 0,
                              thermal: .nominal, sampledAt: 0)
    let intenseSwap = StressInput(cpuPercent: 0, memoryPressure: nil, swapBytesPerSecond: 16 * 1024 * 1024,
                                  thermal: .nominal, sampledAt: 0)
    let swapSignal = StressTracker.score(nominal) == 0 && (StressTracker.score(intenseSwap) ?? 0) > 0

    let pressureWarning = StressInput(cpuPercent: 0, memoryPressure: 0.35, swapBytesPerSecond: 0,
                                      thermal: .nominal, sampledAt: 0)
    let pressureCritical = StressInput(cpuPercent: 0, memoryPressure: 0.6, swapBytesPerSecond: 0,
                                       thermal: .nominal, sampledAt: 0)
    let thermalCritical = StressInput(cpuPercent: 0, memoryPressure: 0, swapBytesPerSecond: 0,
                                      thermal: .critical, sampledAt: 0)
    let warningScore = StressTracker.score(pressureWarning) ?? 0
    let criticalScore = StressTracker.score(pressureCritical) ?? 0
    let thermalScore = StressTracker.score(thermalCritical) ?? 0

    var pressureTracker = StressTracker()
    _ = pressureTracker.update(sample(0, pressure: 0.6, at: 0), now: 0, interval: 5)
    let pressureBefore = pressureTracker.update(sample(0, pressure: 0.6, at: 5), now: 5, interval: 5)
    let pressureAfter = pressureTracker.update(sample(0, pressure: 0.6, at: 10), now: 10, interval: 5)

    var thermalTracker = StressTracker()
    _ = thermalTracker.update(sample(0, thermal: .critical, at: 0), now: 0, interval: 5)
    let thermalAfter = thermalTracker.update(sample(0, thermal: .critical, at: 10), now: 10, interval: 5)

    var cpuTracker = StressTracker()
    for time in stride(from: 0.0, through: 30.0, by: 5.0) {
        _ = cpuTracker.update(sample(100, pressure: 0, at: time), now: time, interval: 5)
    }
    let cpuOnly = cpuTracker.update(sample(100, pressure: 0, at: 40), now: 40, interval: 5)

    var warningTracker = StressTracker()
    for t in [0.0, 10.0, 20.0] {
        _ = warningTracker.update(sample(0, pressure: 0.35, at: t), now: t, interval: 5)
    }
    let persistentWarning = warningTracker.update(sample(0, pressure: 0.35, at: 30), now: 30, interval: 5)

    // 8/16/32/64 GiB: the same available fraction must produce the same score.
    let totals: [Int64] = [8, 16, 32, 64].map { $0 * 1024 * 1024 * 1024 }
    let scaleScores = totals.map { total in
        StressTracker.score(sample(0, available: total / 8, total: total, at: 0)) ?? -1
    }
    let scaleFree = zip(scaleScores.dropFirst(), scaleScores).allSatisfy { abs($0 - $1) < 0.000001 }

    let highUsed32 = StressTracker.score(sample(0, available: 3 * 1024 * 1024 * 1024,
                                                total: 32 * 1024 * 1024 * 1024, at: 0)) ?? 0
    let lowUsed64 = StressTracker.score(sample(0, available: 58 * 1024 * 1024 * 1024,
                                               total: 64 * 1024 * 1024 * 1024, at: 0)) ?? 0
    let scaleMeaning = highUsed32 > lowUsed64 && lowUsed64 < 0.2

    var riseTracker = StressTracker()
    let first = riseTracker.update(sample(30, pressure: 0.25, at: 0), now: 0, interval: 5)
    let brief = riseTracker.update(sample(30, pressure: 0.25, at: 9), now: 9, interval: 5)
    let rise = riseTracker.update(sample(30, pressure: 0.25, at: 10), now: 10, interval: 5)
    _ = riseTracker.update(sample(30, pressure: 0.25, at: 20), now: 20, interval: 5)

    var fallTracker = StressTracker()
    for t in [0.0, 10.0, 20.0, 30.0, 40.0] {
        _ = fallTracker.update(sample(0, pressure: 0.35, at: t), now: t, interval: 5)
    }
    for t in [60.0, 65.0, 70.0, 75.0] {
        _ = fallTracker.update(sample(0, pressure: 0, at: t), now: t, interval: 5)
    }
    let lower = fallTracker.update(sample(0, pressure: 0, at: 80), now: 80, interval: 5)

    var staleTracker = StressTracker()
    _ = staleTracker.update(sample(0, pressure: 0.35, at: 0), now: 0, interval: 5)
    _ = staleTracker.update(sample(0, pressure: 0.35, at: 10), now: 10, interval: 5)
    _ = staleTracker.update(sample(0, pressure: 0.35, at: 20), now: 20, interval: 5)
    _ = staleTracker.update(sample(0, pressure: 0.35, at: 30), now: 30, interval: 5)
    let stale = staleTracker.update(empty, now: 100, interval: 5)
    let restored = staleTracker.update(sample(0, pressure: 0, at: 101), now: 101, interval: 5)

    var gapTracker = StressTracker()
    _ = gapTracker.update(sample(0, pressure: 0.6, at: 0), now: 0, interval: 5)
    let afterGap = gapTracker.update(sample(0, pressure: 0.6, at: 30), now: 30, interval: 5)

    return [
        ("missing samples do not count as sustained high load", afterGap.level < 4),
        ("all-unknown stress input is unavailable, not zero", unavailable),
        ("pressure critical reaches level four after ten seconds", pressureBefore.level < 4 && pressureAfter.level == 4),
        ("thermal critical reaches level four after ten seconds", thermalAfter.level == 4),
        ("high CPU alone cannot force level four", cpuOnly.level < 4),
        ("persistent memory warning reaches level two", persistentWarning.level == 2),
        ("pressure and thermal warnings cannot be hidden", warningScore >= 0.43 && criticalScore >= 0.63 && thermalScore >= 0.63),
        ("available-memory score is scale-free for 8/16/32/64 GiB", scaleFree && scaleMeaning),
        ("inactive swap does not raise stress; active swap contributes", swapSignal),
        ("stress rise requires ten seconds and advances one level", first.level == 0 && brief.level == 0 && rise.level == 1),
        ("stress declines after smoothing and hysteresis", lower.level == 1),
        ("stale measurements freeze stress level", stale.stale && stale.level == 2 && !restored.stale),
    ]
}
