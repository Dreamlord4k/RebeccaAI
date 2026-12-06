import Darwin
import Foundation
import RebeccAICore

struct ModelProcessSample: Equatable, Sendable {
    let cpuPercent: Double?
    let corePercent: Double?
    let residentBytes: UInt64?
    let footprintBytes: UInt64?
    let label: String
    let detail: String
    let loadedSizeBytes: UInt64?
    let loadedVRAMBytes: UInt64?
    let cpuStatus: ResourceStatus
    let memoryStatus: ResourceStatus
    static let unknown = ModelProcessSample(cpuPercent: nil, corePercent: nil, residentBytes: nil,
                                            footprintBytes: nil, label: "Нет данных",
                                            detail: "Процесс выбранной модели не определён",
                                            loadedSizeBytes: nil, loadedVRAMBytes: nil,
                                            cpuStatus: .unavailable, memoryStatus: .unavailable)
}

struct ModelProcessReading: Equatable, Sendable {
    let cpuNanoseconds: UInt64
    let residentBytes: UInt64
    let footprintBytes: UInt64
}

/// Read-only libproc sampler. It only attributes a process when the Ollama
/// server has one loaded model and one Ollama runner with current inventory;
/// cached inventory never establishes identity. Otherwise it shows
/// an explicitly labelled sum of Ollama runners instead of guessing.
final class ModelProcessSampler: @unchecked Sendable {
    private struct Identity: Equatable {
        let pid: pid_t
        let startSec: Int64
        let startUsec: Int32
    }
    private struct Previous {
        let identity: Identity
        let cpuNanoseconds: UInt64
        let wall: TimeInterval
    }
    private let lock = NSLock()
    private var previous: [pid_t: Previous] = [:]

    static func canAttribute(runnerCount:Int,modelCount:Int,selectedFound:Bool,inventoryCurrent:Bool)->Bool {
        inventoryCurrent && runnerCount == 1 && modelCount == 1 && selectedFound
    }

    func sample(models:[OllamaLoadedModel],selectedName:String?,inventoryCurrent:Bool=false)->ModelProcessSample {
        lock.lock()
        defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        let previousWall = previous.values.map(\.wall).min()
        let runners = runnerProcesses()
        guard !runners.isEmpty else {
            previous.removeAll()
            let status: ResourceStatus = models.isEmpty ? .notRunning : .unavailable
            return ModelProcessSample(
                cpuPercent: nil, corePercent: nil, residentBytes: nil, footprintBytes: nil,
                label: models.isEmpty ? "Модель не загружена" : "Нет данных",
                detail: models.isEmpty
                    ? "Ollama не держит выбранную модель в памяти."
                    : "Модель указана загруженной, но процесс Ollama runner не найден.",
                loadedSizeBytes: nil, loadedVRAMBytes: nil,
                cpuStatus: status, memoryStatus: status
            )
        }
        var cpuDelta: UInt64 = 0
        var cpuKnown = true
        var usageMissing = false
        var readings: [ModelProcessReading?] = []
        var seen = Set<pid_t>()
        for process in runners {
            seen.insert(process.identity.pid)
            let usage = rusage(pid: process.identity.pid)
            let reading = usage.map {
                ModelProcessReading(cpuNanoseconds: $0.ri_user_time + $0.ri_system_time,
                                    residentBytes: $0.ri_resident_size,
                                    footprintBytes: $0.ri_phys_footprint)
            }
            readings.append(reading)
            if let reading {
                if let old = previous[process.identity.pid], old.identity == process.identity {
                    if reading.cpuNanoseconds >= old.cpuNanoseconds, now > old.wall {
                        cpuDelta += reading.cpuNanoseconds - old.cpuNanoseconds
                    } else {
                        cpuKnown = false
                    }
                } else {
                    cpuKnown = false
                }
                previous[process.identity.pid] = Previous(identity: process.identity,
                                                          cpuNanoseconds: reading.cpuNanoseconds, wall: now)
            } else {
                // The runner may have exited between discovery and rusage.
                // Drop its baseline and keep every metric unknown rather than
                // presenting a false zero.
                usageMissing = true
                cpuKnown = false
                previous.removeValue(forKey: process.identity.pid)
            }
        }
        previous = previous.filter { seen.contains($0.key) }
        let memory = Self.summedMemory(readings)
        let selected = selectedName.flatMap { name in OllamaClient.selected(models, name: name) }
        let singleModel = Self.canAttribute(runnerCount:runners.count,modelCount:models.count,selectedFound:selected != nil,inventoryCurrent:inventoryCurrent)
        let label = singleModel ? "CPU модели" : "Ollama суммарно"
        let deltaWall = previousWall.map { now - $0 } ?? 0
        let cpu = cpuKnown ? ModelProcessMath.cpuPercent(deltaCPU: cpuDelta, deltaWall: deltaWall,
                                                          activeCPUs: ProcessInfo.processInfo.activeProcessorCount) : nil
        let core = cpuKnown ? ModelProcessMath.corePercent(deltaCPU: cpuDelta, deltaWall: deltaWall) : nil
        let cpuStatus: ResourceStatus = usageMissing ? .unavailable
            : (!cpuKnown ? .measuring : (cpu == nil ? .unavailable : .fresh))
        let memoryStatus: ResourceStatus = memory.resident == nil ? .unavailable : .fresh
        let detail: String
        if singleModel, let selected, usageMissing {
            detail = "\(selected.name), PID \(runners[0].identity.pid); метрики процесса недоступны (процесс завершился или rusage недоступен)."
        } else if singleModel, let selected {
            detail = "\(selected.name), PID \(runners[0].identity.pid), start \(runners[0].identity.startSec). RSS и footprint — libproc."
        } else {
            let suffix = usageMissing ? " Часть метрик недоступна." : ""
            detail = "Сумма \(runners.count) процессов Ollama runner; связь с выбранной моделью неоднозначна.\(suffix)"
        }
        return ModelProcessSample(cpuPercent: cpu, corePercent: core, residentBytes: memory.resident,
                                  footprintBytes: memory.footprint, label: label, detail: detail,
                                  loadedSizeBytes: singleModel ? selected?.sizeBytes : nil,
                                  loadedVRAMBytes: singleModel ? selected?.sizeVRAMBytes : nil,
                                  cpuStatus: cpuStatus, memoryStatus: memoryStatus)
    }

    static func summedMemory(_ readings: [ModelProcessReading?]) -> (resident: UInt64?, footprint: UInt64?) {
        (ModelProcessMath.sum(readings.map { $0?.residentBytes }),
         ModelProcessMath.sum(readings.map { $0?.footprintBytes }))
    }

    private struct Runner {
        let identity: Identity
    }

    private func runnerProcesses() -> [Runner] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 128)
        let actual = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard actual > 0 else { return [] }
        var result: [Runner] = []
        for pid in pids.prefix(Int(actual)) where pid > 0 {
            guard let path = executablePath(pid) else { continue }
            guard let parent = parentProcess(pid), let parentPath = executablePath(parent) else { continue }
            // Ollama uses llama-server in older versions and an `ollama runner`
            // child (MLX/llama.cpp backends) in current versions. The runner is a
            // child of the Ollama server; the server itself is not a runner.
            let isLlamaServer = path.hasSuffix("/llama-server")
                && parentPath.lowercased().contains("ollama")
            let isOllamaRunner = path.hasSuffix("/ollama") && parentPath.hasSuffix("/ollama")
            guard isLlamaServer || isOllamaRunner else { continue }
            guard let info = bsdInfo(pid) else { continue }
            let identity = Identity(pid: pid, startSec: Int64(info.pbi_start_tvsec),
                                    startUsec: Int32(info.pbi_start_tvusec))
            result.append(Runner(identity: identity))
        }
        return result
    }

    private func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    private func parentProcess(_ pid: pid_t) -> pid_t? {
        guard let info = bsdInfo(pid) else { return nil }
        return pid_t(info.pbi_ppid)
    }

    private func bsdInfo(_ pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info
    }

    private func rusage(pid: pid_t) -> rusage_info_v4? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            proc_pid_rusage(pid, RUSAGE_INFO_V4, UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: rusage_info_t?.self))
        }
        return result == 0 ? usage : nil
    }
}
