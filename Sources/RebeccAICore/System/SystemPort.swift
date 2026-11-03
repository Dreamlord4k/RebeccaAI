import Foundation

public protocol SystemPort: Sendable {
    func statistics() async throws -> SystemSnapshot
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot]
}

public enum SystemPortError: Error, LocalizedError {
    case unavailable
    public var errorDescription: String? { "Системные показатели недоступны." }
}
public enum ProcessSort: String, Sendable { case cpu, memory }

public struct SystemSnapshot: Sendable {
    public let cpuPercent: Double?
    public let memoryUsedBytes: Int64?
    public let memoryTotalBytes: Int64?
    public let diskAvailableBytes: Int64?
    public let diskTotalBytes: Int64?
    public let batteryPercent: Double?
    public let onBattery: Bool?
    public init(cpuPercent: Double?, memoryUsedBytes: Int64?, memoryTotalBytes: Int64?,
                diskAvailableBytes: Int64?, diskTotalBytes: Int64?, batteryPercent: Double?, onBattery: Bool?) {
        self.cpuPercent = cpuPercent; self.memoryUsedBytes = memoryUsedBytes; self.memoryTotalBytes = memoryTotalBytes
        self.diskAvailableBytes = diskAvailableBytes; self.diskTotalBytes = diskTotalBytes
        self.batteryPercent = batteryPercent; self.onBattery = onBattery
    }
    public var value: ToolValue {
        .object([
            "cpu_percent": cpuPercent.map(ToolValue.number) ?? .null,
            "memory_used_bytes": memoryUsedBytes.map { .integer(Int($0)) } ?? .null,
            "memory_total_bytes": memoryTotalBytes.map { .integer(Int($0)) } ?? .null,
            "disk_available_bytes": diskAvailableBytes.map { .integer(Int($0)) } ?? .null,
            "disk_total_bytes": diskTotalBytes.map { .integer(Int($0)) } ?? .null,
            "battery_percent": batteryPercent.map(ToolValue.number) ?? .null,
            "on_battery": onBattery.map(ToolValue.boolean) ?? .null,
        ])
    }
}

public struct ProcessSnapshot: Sendable, Equatable {
    public let pid: Int
    public let name: String
    public let cpuPercent: Double
    public let memoryBytes: Int64
    public init(pid: Int, name: String, cpuPercent: Double, memoryBytes: Int64) {
        self.pid = pid; self.name = name; self.cpuPercent = cpuPercent; self.memoryBytes = memoryBytes
    }
    public var value: ToolValue {
        .object(["pid": .integer(pid), "name": .string(name), "cpu_percent": .number(cpuPercent),
                 "memory_bytes": .integer(Int(memoryBytes))])
    }
}
