import Darwin
import Foundation
import RebeccAICore

/// Read-only sampler for Rebecca's own process tree: the app process plus its
/// descendants. It never adds Ollama or any other shared backend.
final class ProcessTreeSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var previous: [ProcessIdentity: UInt64]?
    private var previousWall: TimeInterval?
    private let rootPID: pid_t

    init(rootPID: pid_t = ProcessInfo.processInfo.processIdentifier) {
        self.rootPID = rootPID
    }

    func resetBaseline() {
        lock.lock()
        previous = nil
        previousWall = nil
        lock.unlock()
    }

    func sample(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> ProcessAggregate {
        lock.lock()
        defer { lock.unlock() }
        let readings = treeReadings()
        let aggregate = ProcessTreeMath.aggregate(
            previous: previous,
            previousWall: previousWall,
            current: readings,
            now: now,
            activeCPUs: ProcessInfo.processInfo.activeProcessorCount
        )
        previousWall = now
        if readings.contains(where: { $0.cpuNanoseconds == nil }) {
            previous = nil
        } else {
            previous = Dictionary(uniqueKeysWithValues: readings.compactMap { reading in
                reading.cpuNanoseconds.map { (reading.identity, $0) }
            })
        }
        return aggregate
    }

    private func treeReadings() -> [ProcessReading] {
        let processes = allProcesses()
        var infoByPID: [pid_t: (parent: pid_t, identity: ProcessIdentity)] = [:]
        for pid in processes {
            guard let info = bsdInfo(pid) else { continue }
            infoByPID[pid] = (
                pid_t(info.pbi_ppid),
                ProcessIdentity(pid: pid, startSeconds: Int64(info.pbi_start_tvsec),
                                startMicroseconds: Int32(info.pbi_start_tvusec))
            )
        }
        var children: [pid_t: [pid_t]] = [:]
        for (pid, info) in infoByPID {
            children[info.parent, default: []].append(pid)
        }
        var result: [ProcessReading] = []
        var queue = [rootPID]
        var seen = Set<pid_t>()
        while let pid = queue.popLast() {
            guard seen.insert(pid).inserted, let info = infoByPID[pid] else { continue }
            let usage = rusage(pid)
            let cpu = usage.flatMap { usageInfo -> UInt64? in
                let (value, overflow) = usageInfo.ri_user_time.addingReportingOverflow(usageInfo.ri_system_time)
                return overflow ? nil : value
            }
            result.append(ProcessReading(identity: info.identity, cpuNanoseconds: cpu,
                                         footprintBytes: usage?.ri_phys_footprint))
            queue.append(contentsOf: children[pid] ?? [])
        }
        return result
    }

    private func allProcesses() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 128)
        let actual = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard actual > 0 else { return [] }
        return Array(pids.prefix(Int(actual))).filter { $0 > 0 }
    }

    private func bsdInfo(_ pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info
    }

    private func rusage(_ pid: pid_t) -> rusage_info_v4? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            proc_pid_rusage(pid, RUSAGE_INFO_V4,
                            UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: rusage_info_t?.self))
        }
        return result == 0 ? usage : nil
    }
}
