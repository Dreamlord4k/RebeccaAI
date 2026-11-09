import Foundation

/// Stable process identity: PID alone is not enough because macOS reuses PIDs.
public struct ProcessIdentity: Hashable, Sendable {
    public let pid: Int32
    public let startSeconds: Int64
    public let startMicroseconds: Int32

    public init(pid: Int32, startSeconds: Int64, startMicroseconds: Int32) {
        self.pid = pid
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
    }
}

/// One member of Rebecca's process tree. Either metric may be missing; the
/// identity is still known, so PID reuse can be detected without inventing 0.
public struct ProcessReading: Equatable, Sendable {
    public let identity: ProcessIdentity
    public let cpuNanoseconds: UInt64?
    public let footprintBytes: UInt64?

    public init(identity: ProcessIdentity, cpuNanoseconds: UInt64?, footprintBytes: UInt64?) {
        self.identity = identity
        self.cpuNanoseconds = cpuNanoseconds
        self.footprintBytes = footprintBytes
    }
}

public struct ProcessAggregate: Equatable, Sendable {
    public let cpuPercent: Double?
    public let cpuStatus: ResourceStatus
    public let footprintBytes: UInt64?
    public let memoryStatus: ResourceStatus
    public let processCount: Int
}

public enum ProcessTreeMath {
    /// Sum of user+system CPU deltas over monotonic elapsed and active logical
    /// CPUs, scaled to 0–100% of the whole Mac. A new/disappeared PID or a
    /// non-monotonic counter resets the CPU baseline; a truly idle delta is 0.
    public static func aggregate(previous: [ProcessIdentity: UInt64]?,
                                 previousWall: TimeInterval?,
                                 current: [ProcessReading],
                                 now: TimeInterval,
                                 activeCPUs: Int) -> ProcessAggregate {
        let memory = footprint(current)
        let memoryStatus: ResourceStatus = memory == nil ? .unavailable : .fresh
        guard !current.isEmpty else {
            return ProcessAggregate(cpuPercent: nil, cpuStatus: .unavailable,
                                    footprintBytes: nil, memoryStatus: .unavailable, processCount: 0)
        }
        guard let previous, let previousWall, now > previousWall, activeCPUs > 0 else {
            return ProcessAggregate(cpuPercent: nil, cpuStatus: .measuring,
                                    footprintBytes: memory, memoryStatus: memoryStatus,
                                    processCount: current.count)
        }
        let currentCPU = Dictionary(uniqueKeysWithValues: current.compactMap { reading in
            reading.cpuNanoseconds.map { (reading.identity, $0) }
        })
        let currentIDs = Set(current.map(\.identity))
        guard currentCPU.count == current.count,
              Set(previous.keys) == currentIDs,
              previousWall.isFinite, now.isFinite else {
            return ProcessAggregate(cpuPercent: nil, cpuStatus: .measuring,
                                    footprintBytes: memory, memoryStatus: memoryStatus,
                                    processCount: current.count)
        }
        var delta: UInt64 = 0
        for (identity, cpu) in currentCPU {
            guard let old = previous[identity], cpu >= old else {
                return ProcessAggregate(cpuPercent: nil, cpuStatus: .measuring,
                                        footprintBytes: memory, memoryStatus: memoryStatus,
                                        processCount: current.count)
            }
            let (next, overflow) = delta.addingReportingOverflow(cpu - old)
            guard !overflow else {
                return ProcessAggregate(cpuPercent: nil, cpuStatus: .unavailable,
                                        footprintBytes: memory, memoryStatus: memoryStatus,
                                        processCount: current.count)
            }
            delta = next
        }
        let elapsed = now - previousWall
        let value = 100.0 * (Double(delta) / 1_000_000_000.0) / (elapsed * Double(activeCPUs))
        let percent = value.isFinite ? min(100, max(0, value)) : nil
        return ProcessAggregate(cpuPercent: percent, cpuStatus: percent == nil ? .unavailable : .fresh,
                                footprintBytes: memory, memoryStatus: memoryStatus,
                                processCount: current.count)
    }

    /// Sum of `phys_footprint`. Repeated shared pages are possible; this is not
    /// unique physical bytes and must be labelled as a sum of process footprints.
    public static func footprint(_ readings: [ProcessReading]) -> UInt64? {
        guard !readings.isEmpty else { return nil }
        var total: UInt64 = 0
        for reading in readings {
            guard let value = reading.footprintBytes else { return nil }
            let (next, overflow) = total.addingReportingOverflow(value)
            guard !overflow else { return nil }
            total = next
        }
        return total
    }
}
