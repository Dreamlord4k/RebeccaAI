import Darwin
import Foundation
import RebeccAICore

struct StressSampler {
    private var previousCPU: [UInt32]?
    private var previousSwap: (pages: UInt64, time: TimeInterval)?
    private let system = SystemAdapter()
    private var lastPowerCheck: TimeInterval = -.infinity
    private var onBattery = false

    mutating func sample(now: TimeInterval, memoryPressure: Double?) -> (StressInput, TimeInterval) {
        if now - lastPowerCheck >= (onBattery ? 120 : 60) {
            onBattery = system.batteryInfo().onBattery ?? false
            lastPowerCheck = now
        }
        let ticks = system.cpuTicks()
        let cpu = previousCPU.flatMap { old in ticks.flatMap { SystemParsing.cpuPercent(before: old, after: $0) } }
        previousCPU = ticks
        let swap = swapActivity(now: now)
        let pressure = currentMemoryPressure() ?? memoryPressure
        let thermal: ThermalLevel
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = .nominal
        case .fair: thermal = .fair
        case .serious: thermal = .serious
        case .critical: thermal = .critical
        @unknown default: thermal = .unknown
        }
        return (StressInput(cpuPercent: cpu, memoryPressure: pressure, swapBytesPerSecond: swap,
                            thermal: thermal, sampledAt: now, memoryUsedBytes: system.memoryUsage()), onBattery ? 15 : 5)
    }

    private func currentMemoryPressure() -> Double? {
        // This XNU sysctl is best-effort; retain dispatch events as fallback if absent.
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0,
              size == MemoryLayout<Int32>.size else { return nil }
        return MemoryPressureReading.normalized(kernelLevel: level)
    }

    private mutating func swapActivity(now: TimeInterval) -> Double? {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard status == KERN_SUCCESS, host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else {
            previousSwap = nil; return nil
        }
        let (pages, overflow) = info.swapins.addingReportingOverflow(info.swapouts)
        guard !overflow else { previousSwap = nil; return nil }
        defer { previousSwap = (pages, now) }
        guard let previousSwap else { return nil }
        return SwapActivity.bytesPerSecond(previousPages: previousSwap.pages, currentPages: pages,
                                           pageSize: UInt64(pageSize), elapsed: now - previousSwap.time)
    }
}
