import Darwin
import Foundation
import RebeccAICore

struct StressSampler {
    private var previousCPU: [UInt32]?
    private let system = SystemAdapter()
    private var lastPowerCheck: TimeInterval = -.infinity
    private var onBattery = false

    mutating func sample(now: TimeInterval) -> (StressInput, TimeInterval) {
        if now - lastPowerCheck >= (onBattery ? 120 : 60) {
            onBattery = system.batteryInfo().onBattery ?? false
            lastPowerCheck = now
        }
        let ticks = system.cpuTicks()
        let cpu = previousCPU.flatMap { old in ticks.flatMap { SystemParsing.cpuPercent(before: old, after: $0) } }
        previousCPU = ticks
        let thermal: ThermalLevel
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = .nominal
        case .fair: thermal = .fair
        case .serious: thermal = .serious
        case .critical: thermal = .critical
        @unknown default: thermal = .unknown
        }
        return (StressInput(cpuPercent: cpu, memoryPressure: memoryPressure(), swapBytes: swapUsed(),
                            thermal: thermal, sampledAt: now), onBattery ? 15 : 5)
    }

    private func memoryPressure() -> Double? {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        let total = ProcessInfo.processInfo.physicalMemory
        guard status == KERN_SUCCESS, host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS, total > 0 else { return nil }
        let pages = UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        return min(1, Double(pages) * Double(pageSize) / Double(total))
    }

    private func swapUsed() -> Double? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return Double(usage.xsu_used)
    }
}
