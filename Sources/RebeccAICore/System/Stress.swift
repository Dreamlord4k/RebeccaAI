import Foundation

public enum ThermalLevel: Equatable, Sendable { case nominal, fair, serious, critical, unknown }

public struct StressInput: Sendable {
    public let cpuPercent: Double?
    public let memoryPressure: Double?
    public let memoryUsedBytes: Int64?
    public let swapBytesPerSecond: Double?
    public let thermal: ThermalLevel
    public let sampledAt: TimeInterval
    public init(cpuPercent: Double?, memoryPressure: Double?, swapBytesPerSecond: Double?, thermal: ThermalLevel, sampledAt: TimeInterval, memoryUsedBytes: Int64? = nil) {
        self.cpuPercent = cpuPercent; self.memoryPressure = memoryPressure; self.swapBytesPerSecond = swapBytesPerSecond; self.memoryUsedBytes = memoryUsedBytes
        self.thermal = thermal; self.sampledAt = sampledAt
    }
}

public struct StressState: Equatable, Sendable {
    public let level: Int
    public let score: Double?
    public let stale: Bool
}

public struct StressTracker: Sendable {
    private var level = 0
    private var average: Double?
    private var lastTime: TimeInterval?
    private var highSince: TimeInterval?
    private var candidate: Int?
    private var candidateSince: TimeInterval?
    private let thresholds = [0.2, 0.4, 0.6, 0.8]
    public init() {}

    public mutating func update(_ input: StressInput, now: TimeInterval, interval: TimeInterval) -> StressState {
        guard now.isFinite, input.sampledAt.isFinite, interval.isFinite, interval > 0,
              now >= input.sampledAt, now - input.sampledAt <= 2 * interval,
              let current = Self.score(input) else {
            candidate = nil; candidateSince = nil; highSince = nil
            return StressState(level: level, score: average, stale: true)
        }
        if let lastTime, now - lastTime > 2 * interval {
            highSince = nil; candidate = nil; candidateSince = nil
        }
        if let previous = average, let lastTime {
            let dt = max(0, now - lastTime)
            average = previous + (current - previous) * (1 - exp(-dt / 20))
        } else { average = current }
        lastTime = now
        let smoothed = average ?? current
        let cpuCritical = input.cpuPercent.map { $0.isFinite && $0 >= 90 && $0 <= 100 } ?? false
        let memoryCritical = input.memoryUsedBytes.map { $0 > 30 * 1024 * 1024 * 1024 } ?? false
        if cpuCritical || memoryCritical {
            if highSince == nil { highSince = now }
            if let since = highSince, now - since >= 10 {
                level = 4; candidate = nil; candidateSince = nil
                return StressState(level: level, score: average, stale: false)
            }
        } else { highSince = nil }
        let direction: Int?
        if level < 4 && smoothed >= thresholds[level] + 0.03 { direction = 1 }
        else if level > 0 && smoothed < thresholds[level - 1] - 0.05 { direction = -1 }
        else { direction = nil }
        if direction != candidate { candidate = direction; candidateSince = direction == nil ? nil : now }
        if let direction, let since = candidateSince, now - since >= (direction > 0 ? 10 : 20) {
            level = max(0, min(4, level + direction)); candidate = nil; candidateSince = nil
        }
        return StressState(level: level, score: average, stale: false)
    }

    public static func score(_ input: StressInput) -> Double? {
        func normalized(_ number: Double?, divisor: Double) -> Double? {
            guard let number, number.isFinite, number >= 0 else { return nil }
            return min(1, number / divisor)
        }
        let thermal: Double?
        switch input.thermal {
        case .nominal: thermal = 0
        case .fair: thermal = 0.35
        case .serious: thermal = 0.75
        case .critical: thermal = 1
        case .unknown: thermal = nil
        }
        let values: [(Double?, Double)] = [(normalized(input.cpuPercent, divisor: 100), 0.35),
                                          (normalized(input.memoryPressure, divisor: 0.6), 0.35),
                                          (normalized(input.memoryUsedBytes.map(Double.init), divisor: 30 * 1024 * 1024 * 1024), 0.25),
                                          (normalized(input.swapBytesPerSecond, divisor: 16 * 1024 * 1024), 0.15),
                                          (thermal, 0.15)]
        var total = 0.0, weight = 0.0
        for (value, importance) in values { if let value { total += value * importance; weight += importance } }
        guard weight > 0 else { return nil }
        var score = total / weight
        if let pressure = input.memoryPressure, pressure.isFinite {
            if pressure >= 0.6 { score = max(score, 0.64) }
            else if pressure >= 0.35 { score = max(score, 0.44) }
        }
        if let cpu = input.cpuPercent, cpu.isFinite, cpu >= 0, cpu <= 100 {
            if cpu >= 80 { score = max(score, 0.64) }
            else if cpu >= 70 { score = max(score, 0.44) }
        }
        if input.thermal == .critical { score = max(score, 0.64) }
        return score
    }
}

public enum SwapActivity {
    public static func bytesPerSecond(previousPages: UInt64, currentPages: UInt64,
                                      pageSize: UInt64, elapsed: TimeInterval) -> Double? {
        guard currentPages >= previousPages, pageSize > 0, elapsed.isFinite, elapsed > 0 else { return nil }
        return Double(currentPages - previousPages) * Double(pageSize) / elapsed
    }
}

public enum MemoryPressureReading {
    public static func normalized(kernelLevel: Int32) -> Double? {
        switch kernelLevel {
        case 1: return 0
        case 2: return 0.35
        case 4: return 0.6
        default: return nil
        }
    }
}
