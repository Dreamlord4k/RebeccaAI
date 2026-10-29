import Foundation

public enum SystemParsing {
    public static func cpuPercent(before: [UInt32], after: [UInt32]) -> Double? {
        guard before.count == 4, after.count == 4 else { return nil }
        let delta = zip(after, before).map { Double($0 &- $1) }
        let total = delta.reduce(0, +)
        guard total > 0 else { return nil }
        return min(100, max(0, (total - delta[2]) / total * 100))
    }

    public static func processes(_ output: String, sort: ProcessSort, limit: Int) -> [ProcessSnapshot] {
        guard limit > 0 else { return [] }
        let processes: [ProcessSnapshot] = output.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(maxSplits: 3, whereSeparator: \.isWhitespace)
            guard fields.count == 4, let pid = Int(fields[0]), pid > 0,
                  let cpu = Double(fields[1]), cpu.isFinite, cpu >= 0,
                  let kib = Int64(fields[2]), kib >= 0 else { return nil }
            let (bytes, overflow) = kib.multipliedReportingOverflow(by: 1024)
            let name = (String(fields[3]) as NSString).lastPathComponent
            guard !overflow, !name.isEmpty else { return nil }
            return ProcessSnapshot(pid: pid, name: name, cpuPercent: cpu, memoryBytes: bytes)
        }
        return Array(processes.sorted { a, b in
            if sort == .cpu, a.cpuPercent != b.cpuPercent { return a.cpuPercent > b.cpuPercent }
            if sort == .memory, a.memoryBytes != b.memoryBytes { return a.memoryBytes > b.memoryBytes }
            return a.pid < b.pid
        }.prefix(limit))
    }
}
