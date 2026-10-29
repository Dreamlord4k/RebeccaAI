import RebeccAICore

private struct FakeSystem: SystemPort {
    func statistics() async throws -> SystemSnapshot {
        SystemSnapshot(cpuPercent: nil, memoryUsedBytes: 10, memoryTotalBytes: 20,
                       diskAvailableBytes: nil, diskTotalBytes: nil, batteryPercent: nil, onBattery: nil)
    }
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] {
        [ProcessSnapshot(pid: 3, name: "test", cpuPercent: 2, memoryBytes: 1024)]
    }
}

func systemChecks() async -> [(String, Bool)] {
    let input = """
    3 4.5 12 /Applications/My App.app/Contents/MacOS/My App
    8 201.0 100 /usr/bin/worker
    5 1.0 300 /bin/other
    broken 3.0 100 bad
    9 nan 2 bad
    """
    let cpuSorted = SystemParsing.processes(input, sort: .cpu, limit: 2)
    let memorySorted = SystemParsing.processes(input, sort: .memory, limit: 1)
    let registry = ToolRegistry.builtins
    let stats = registry.tools["system_stats"]
    let top = registry.tools["top_processes"]
    let empty = try? stats?.definition.validate([:])
    let topArgs = try? top?.definition.validate(["sort": .string("memory"), "limit": .integer(1)])
    let invalid = (try? top?.definition.validate(["sort": .string("network")])) == nil
    var unavailable = false
    if let stats, let args = empty {
        do { _ = try await stats.run(args, ToolContext()) } catch SystemPortError.unavailable { unavailable = true } catch {}
    }
    let result: ToolValue?
    if let stats, let args = empty { result = try? await stats.run(args, ToolContext(system: FakeSystem())) } else { result = nil }
    let topResult: ToolValue?
    if let top, let args = topArgs { topResult = try? await top.run(args, ToolContext(system: FakeSystem())) } else { topResult = nil }
    let hasNull: Bool
    if case .object(let fields)? = result { hasNull = fields["cpu_percent"] == .null && fields["battery_percent"] == .null }
    else { hasNull = false }
    return [
        ("CPU delta and idle percentage", SystemParsing.cpuPercent(before: [10, 20, 30, 40], after: [20, 30, 75, 50]) == 40),
        ("CPU unavailable with no delta", SystemParsing.cpuPercent(before: [0, 0, 0, 0], after: [0, 0, 0, 0]) == nil),
        ("CPU counters wrap safely", SystemParsing.cpuPercent(before: [UInt32.max - 4, 0, 0, 0], after: [5, 0, 10, 0]) == 50),
        ("process CPU sort and basename", cpuSorted.map(\.pid) == [8, 3] && cpuSorted[1].name == "My App"),
        ("process memory sort and units", memorySorted.first?.pid == 5 && memorySorted.first?.memoryBytes == 307200),
        ("system tools discovered and reject invalid sort", stats != nil && top != nil && invalid),
        ("unavailable metrics are explicit", unavailable && hasNull),
        ("process tool calls system port", topResult == .array([ProcessSnapshot(pid: 3, name: "test", cpuPercent: 2, memoryBytes: 1024).value])),
    ]
}
