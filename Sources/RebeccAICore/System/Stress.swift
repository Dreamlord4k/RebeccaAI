import Foundation

public enum ThermalLevel: Equatable, Sendable { case nominal, fair, serious, critical, unknown }

public struct StressInput: Sendable {
    public let cpuPercent: Double?
    public let memoryPressure: Double?
    public let memoryAvailableBytes: Int64?
    public let memoryTotalBytes: Int64?
    public let swapBytesPerSecond: Double?
    public let thermal: ThermalLevel
    public let sampledAt: TimeInterval
    public init(cpuPercent: Double?, memoryPressure: Double?, memoryAvailableBytes: Int64? = nil,
                memoryTotalBytes: Int64? = nil, swapBytesPerSecond: Double?,
                thermal: ThermalLevel, sampledAt: TimeInterval) {
        self.cpuPercent = cpuPercent
        self.memoryPressure = memoryPressure
        self.memoryAvailableBytes = memoryAvailableBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.swapBytesPerSecond = swapBytesPerSecond
        self.thermal = thermal
        self.sampledAt = sampledAt
    }
}

public struct StressState: Equatable, Sendable {
    public let level: Int
    public let score: Double?
    public let stale: Bool
    public init(level: Int, score: Double?, stale: Bool) {
        self.level = level
        self.score = score
        self.stale = stale
    }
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
        // Memory pressure and critical thermal state are the only direct level-4
        // conditions. High CPU alone never proves a resource shortage.
        let pressureCritical = input.memoryPressure.map { $0.isFinite && $0 >= 0.6 } ?? false
        let thermalCritical = input.thermal == .critical
        if pressureCritical || thermalCritical {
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
            guard let number, number.isFinite, number >= 0, divisor > 0 else { return nil }
            return min(1, number / divisor)
        }
        let available: Double? = {
            guard let free = input.memoryAvailableBytes, let total = input.memoryTotalBytes,
                  free >= 0, total > 0, free <= total else { return nil }
            return min(1, max(0, 1 - Double(free) / Double(total)))
        }()
        let thermal: Double?
        switch input.thermal {
        case .nominal: thermal = 0
        case .fair: thermal = 0.35
        case .serious: thermal = 0.75
        case .critical: thermal = 1
        case .unknown: thermal = nil
        }
        let values: [(Double?, Double)] = [(normalized(input.memoryPressure, divisor: 0.6), 0.40),
                                          (available, 0.25),
                                          (normalized(input.swapBytesPerSecond, divisor: 16 * 1024 * 1024), 0.15),
                                          (thermal, 0.15),
                                          (normalized(input.cpuPercent, divisor: 100), 0.05)]
        var total = 0.0, weight = 0.0
        for (value, importance) in values { if let value { total += value * importance; weight += importance } }
        guard weight > 0 else { return nil }
        var score = total / weight
        if let pressure = input.memoryPressure, pressure.isFinite {
            if pressure >= 0.6 { score = max(score, 0.64) }
            else if pressure >= 0.35 { score = max(score, 0.44) }
        }
        if input.thermal == .critical { score = max(score, 0.64) }
        else if input.thermal == .serious { score = max(score, 0.44) }
        return min(1, max(0, score))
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
