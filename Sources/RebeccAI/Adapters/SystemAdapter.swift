import Darwin
import Foundation
import IOKit.ps
import RebeccAICore

struct SystemAdapter: SystemPort {
    func statistics() async throws -> SystemSnapshot {
        let before = cpuTicks()
        try await Task.sleep(nanoseconds: 250_000_000)
        let after = cpuTicks()
        let cpu = before.flatMap { first in after.flatMap { SystemParsing.cpuPercent(before: first, after: $0) } }
        let memory = memoryUsage()
        let disk = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        let battery = batteryInfo()
        return SystemSnapshot(cpuPercent: cpu, memoryUsedBytes: memory,
            memoryTotalBytes: Int64(exactly: ProcessInfo.processInfo.physicalMemory),
            diskAvailableBytes: disk?.volumeAvailableCapacity.map(Int64.init),
            diskTotalBytes: disk?.volumeTotalCapacity.map(Int64.init),
            batteryPercent: battery.percent, onBattery: battery.onBattery)
    }

    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] {
        let collector = ProcessCollector()
        let output = try await withTaskCancellationHandler {
            let output = try await Task.detached { try collector.run() }.value
            try Task.checkCancellation()
            return output
        } onCancel: { collector.cancel() }
        return SystemParsing.processes(output, sort: sort, limit: limit)
    }

    func cpuTicks() -> [UInt32]? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return withUnsafeBytes(of: info.cpu_ticks) { Array($0.bindMemory(to: UInt32.self)) }
    }

    func memoryUsage() -> Int64? {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard status == KERN_SUCCESS, host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else { return nil }
        let pages = UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        let (bytes, overflow) = pages.multipliedReportingOverflow(by: UInt64(pageSize))
        return overflow ? nil : Int64(exactly: bytes)
    }

    /// Free + inactive + speculative pages. This is an available-memory estimate,
    /// not a guarantee: the kernel can reclaim or compress pages at any time.
    func memoryAvailable() -> Int64? {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard status == KERN_SUCCESS, host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else { return nil }
        let pages = UInt64(info.free_count) + UInt64(info.inactive_count) + UInt64(info.speculative_count)
        let (bytes, overflow) = pages.multipliedReportingOverflow(by: UInt64(pageSize))
        return overflow ? nil : Int64(exactly: bytes)
    }

    /// Best-effort public XNU pressure level. The dispatch-source fallback is not
    /// duplicated here; a missing sysctl stays unknown.
    func memoryPressure() -> Double? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0,
              size == MemoryLayout<Int32>.size else { return nil }
        return MemoryPressureReading.normalized(kernelLevel: level)
    }

    func batteryInfo() -> (percent: Double?, onBattery: Bool?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, nil) }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let current = (description[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue
            let maximum = (description[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue
            let percent = current.flatMap { value in maximum.flatMap { $0 > 0 ? min(100, max(0, value / $0 * 100)) : nil } }
            let state = description[kIOPSPowerSourceStateKey] as? String
            let onBattery = state == kIOPSBatteryPowerValue ? true : (state == kIOPSACPowerValue ? false : nil)
            return (percent, onBattery)
        }
        return (nil, nil)
    }
}
