import Foundation

public enum ModelProcessMath {
    /// CPU share of all active logical CPUs. `deltaCPU` is user+system nanoseconds.
    public static func cpuPercent(deltaCPU: UInt64, deltaWall: TimeInterval, activeCPUs: Int) -> Double? {
        guard deltaWall > 0, activeCPUs > 0, deltaCPU > 0 else { return nil }
        let value = 100.0 * (Double(deltaCPU) / 1_000_000_000.0) / (deltaWall * Double(activeCPUs))
        return value.isFinite ? min(100, max(0, value)) : nil
    }

    /// Core-scale CPU where one core is 100% (Activity Monitor-style).
    public static func corePercent(deltaCPU: UInt64, deltaWall: TimeInterval) -> Double? {
        guard deltaWall > 0, deltaCPU > 0 else { return nil }
        let value = 100.0 * (Double(deltaCPU) / 1_000_000_000.0) / deltaWall
        return value.isFinite ? min(100 * 1024, max(0, value)) : nil
    }

    /// Sums readings only when every process was measured; an unavailable
    /// process must stay "no data" instead of being counted as zero bytes.
    public static func sum(_ values: [UInt64?]) -> UInt64? {
        guard !values.isEmpty else { return nil }
        var total: UInt64 = 0
        for value in values {
            guard let value else { return nil }
            let (next, overflow) = total.addingReportingOverflow(value)
            guard !overflow else { return nil }
            total = next
        }
        return total
    }
}
