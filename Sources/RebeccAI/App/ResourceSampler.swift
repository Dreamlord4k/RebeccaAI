import Combine
import Darwin
import Foundation
import RebeccAICore

struct ResourceOutput {
    let timestamp: TimeInterval
    let appCPU: ResourceSnapshot
    let appMemory: ResourceSnapshot
    let systemCPU: ResourceSnapshot
    let systemMemory: ResourceSnapshot
    let gpu: ResourceSnapshot
    let thermal: ResourceSnapshot
    let memoryPressure: ResourceSnapshot
    let swap: ResourceSnapshot
    let diskUsedBytes: Int64?
    let diskTotalBytes: Int64?
    let modelCPU: ResourceSnapshot
    let modelMemory: ResourceSnapshot
    let modelLabel: String
    let modelDetail: String
    let modelLoadedBytes: UInt64?
    let modelVRAMBytes: UInt64?
    let stress: StressState
    let stressInput: StressInput
    let onBattery: Bool?
}

/// The single resource sampling loop. It owns app/system/model/GPU/thermal
/// measurements and feeds both the HUD and the stress tracker. Views never
/// create their own timers.
@MainActor
final class ResourceSampler: ObservableObject {
    @Published private(set) var output: ResourceOutput?
    @Published private(set) var stress = StressState(level: 0, score: nil, stale: true)
    @Published private(set) var hudVisible = false
    var onStressUpdate: ((StressState, StressInput, Bool?) -> Void)?

    private let system = SystemAdapter()
    private let processTree = ProcessTreeSampler()
    private let gpuProvider: any GPUProviding
    private let modelSample: @MainActor () -> ModelProcessSample
    private var task: Task<Void, Never>?
    private var hudSubscribers = 0
    private var energySaving = true
    private var previousTicks: [UInt32]?
    private var previousSwap: (pages: UInt64, time: TimeInterval)?
    private var diskUsed: Int64?
    private var diskTotal: Int64?
    private var diskAt: TimeInterval = -.infinity
    private var powerAt: TimeInterval = -.infinity
    private var onBattery: Bool?
    private var lastSample: TimeInterval?
    private var lastInterval: TimeInterval = 5
    private var stressTracker = StressTracker()
    private var lastStressAt: TimeInterval = -.infinity
    private var lastStressInput: StressInput?
    private var lastStressState = StressState(level: 0, score: nil, stale: true)

    init(gpuProvider: any GPUProviding = IORegistryGPUProvider(),
         modelSample: @escaping @MainActor () -> ModelProcessSample = { .unknown }) {
        self.gpuProvider = gpuProvider
        self.modelSample = modelSample
    }

    var currentInterval: TimeInterval {
        if hudSubscribers > 0 {
            return EnergyPolicy.menuInterval(enabled: energySaving, onBattery: onBattery)
        }
        return EnergyPolicy.stressInterval(enabled: energySaving, onBattery: onBattery)
    }

    func setEnergySaving(_ enabled: Bool) {
        energySaving = enabled
    }

    func setHUDVisible(_ visible: Bool) {
        let wasVisible = hudSubscribers > 0
        hudSubscribers = max(0, hudSubscribers + (visible ? 1 : -1))
        hudVisible = hudSubscribers > 0
        if wasVisible != hudVisible, task != nil { restart() }
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.sample()
                let interval = self.currentInterval
                do { try await Task.sleep(for: .seconds(interval)) } catch { break }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        hudSubscribers = 0
        hudVisible = false
    }

    private func restart() {
        task?.cancel()
        task = nil
        start()
    }

    private func sample() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - powerAt >= (onBattery == true ? 120 : 60) {
            onBattery = system.batteryInfo().onBattery
            powerAt = now
        }
        let interval = currentInterval
        if let lastSample, EnergyPolicy.needsReset(elapsed: now - lastSample, interval: lastInterval) {
            previousTicks = nil
            previousSwap = nil
            processTree.resetBaseline()
            stressTracker = StressTracker()
            lastStressAt = -.infinity
            lastStressState = StressState(level: 0, score: nil, stale: true)
        }
        lastSample = now
        lastInterval = interval

        let ticks = system.cpuTicks()
        let hadPreviousTicks = previousTicks != nil
        let systemCPU = previousTicks.flatMap { old in ticks.flatMap { SystemParsing.cpuPercent(before: old, after: $0) } }
        previousTicks = ticks

        let app = processTree.sample(now: now)
        let pressure = system.memoryPressure()
        let (swap, swapStatus) = swapActivity(now: now)
        let thermal = thermalLevel()
        let totalMemory = Int64(exactly: ProcessInfo.processInfo.physicalMemory)
        let availableMemory = system.memoryAvailable()
        let model = modelSample()

        let stressInterval = EnergyPolicy.stressInterval(enabled: energySaving, onBattery: onBattery)
        if lastStressAt == -.infinity || now - lastStressAt >= stressInterval {
            let input = StressInput(cpuPercent: systemCPU, memoryPressure: pressure,
                                    memoryAvailableBytes: availableMemory,
                                    memoryTotalBytes: totalMemory,
                                    swapBytesPerSecond: swap, thermal: thermal, sampledAt: now)
            lastStressState = stressTracker.update(input, now: now, interval: stressInterval)
            lastStressInput = input
            lastStressAt = now
            stress = lastStressState
            onStressUpdate?(lastStressState, input, onBattery)
        }

        if now - diskAt >= 30 {
            diskAt = now
            let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
            if let capacity = volume?.volumeTotalCapacity, let available = volume?.volumeAvailableCapacity, capacity > 0 {
                diskTotal = Int64(capacity)
                diskUsed = max(0, Int64(capacity) - Int64(available))
            } else {
                diskTotal = nil
                diskUsed = nil
            }
        }

        let timestamp = now
        let appCPU = ResourceSnapshot(
            kind: .cpu, value: app.cpuPercent, unit: .percent, timestamp: timestamp,
            source: "proc_pid_rusage app process tree", attribution: .app,
            status: app.cpuStatus,
            detail: "\(app.processCount) проц.; PID + start, дельта CPU / время / активные CPU"
        )
        let appMemory = ResourceSnapshot(
            kind: .memory, value: app.footprintBytes.map(Double.init), unit: .bytes, timestamp: timestamp,
            source: "phys_footprint app process tree", attribution: .app,
            status: app.memoryStatus,
            detail: "Сумма phys_footprint процессов; общие страницы могут учитываться повторно"
        )
        let systemCPUSnapshot = ResourceSnapshot(
            kind: .cpu, value: systemCPU, unit: .percent, timestamp: timestamp,
            source: "host_statistics HOST_CPU_LOAD_INFO", attribution: .system,
            status: hadPreviousTicks ? (systemCPU == nil ? .unavailable : .fresh) : .measuring,
            detail: "Загрузка всего Mac, не только Ребекки"
        )
        let memoryUsed = system.memoryUsage()
        let systemMemorySnapshot = ResourceSnapshot(
            kind: .memory, value: memoryUsed.map(Double.init), unit: .bytes, timestamp: timestamp,
            source: "host_statistics64 active+wire+compressor", attribution: .system,
            status: memoryUsed == nil ? .unavailable : .fresh,
            detail: "Системная память; не сумма процессов"
        )
        let gpuSample = gpuProvider.sample()
        let gpu = ResourceSnapshot(
            kind: .gpu, value: gpuSample.value, unit: .percent, timestamp: timestamp,
            source: gpuSample.source, attribution: .system,
            status: gpuSample.value == nil ? .unavailable : .fresh,
            detail: gpuSample.value == nil ? (gpuSample.unavailableReason ?? "Источник GPU недоступен")
                                           : "Общая загрузка GPU; не доля Ребекки"
        )
        let thermalSnapshot = ResourceSnapshot(
            kind: .temperature, value: nil, unit: .thermalState, timestamp: timestamp,
            source: "ProcessInfo.thermalState", attribution: .system,
            status: thermal == .unknown ? .unavailable : .fresh,
            detail: "Проверенного источника °C нет; показано тепловое состояние",
            thermalLevel: thermal
        )
        let pressureSnapshot = ResourceSnapshot(
            kind: .memoryPressure, value: pressure, unit: .ratio, timestamp: timestamp,
            source: "kern.memorystatus_vm_pressure_level", attribution: .system,
            status: pressure == nil ? .unavailable : .fresh,
            detail: "Давление памяти ядра, нормализовано 0…1"
        )
        let swapSnapshot = ResourceSnapshot(
            kind: .swap, value: swap, unit: .bytesPerSecond, timestamp: timestamp,
            source: "host_statistics64 swapins+swapouts", attribution: .system,
            status: swapStatus,
            detail: "Скорость swap за интервал; первый замер — measuring"
        )
        let modelCPU = ResourceSnapshot(
            kind: .cpu, value: model.cpuPercent, unit: .percent, timestamp: timestamp,
            source: "Ollama runners / proc_pid_rusage", attribution: .sharedBackend,
            status: model.cpuStatus,
            detail: model.detail
        )
        let modelMemory = ResourceSnapshot(
            kind: .memory, value: model.residentBytes.map(Double.init), unit: .bytes, timestamp: timestamp,
            source: "Ollama runners / phys_footprint", attribution: .sharedBackend,
            status: model.memoryStatus,
            detail: model.detail
        )

        let result = ResourceOutput(
            timestamp: timestamp, appCPU: appCPU, appMemory: appMemory,
            systemCPU: systemCPUSnapshot, systemMemory: systemMemorySnapshot, gpu: gpu, thermal: thermalSnapshot,
            memoryPressure: pressureSnapshot, swap: swapSnapshot,
            diskUsedBytes: diskUsed, diskTotalBytes: diskTotal,
            modelCPU: modelCPU, modelMemory: modelMemory,
            modelLabel: model.label, modelDetail: model.detail,
            modelLoadedBytes: model.loadedSizeBytes, modelVRAMBytes: model.loadedVRAMBytes,
            stress: lastStressState,
            stressInput: lastStressInput ?? StressInput(cpuPercent: nil, memoryPressure: nil,
                                                        swapBytesPerSecond: nil, thermal: thermal,
                                                        sampledAt: now),
            onBattery: onBattery
        )
        output = result
    }

    private func swapActivity(now: TimeInterval) -> (Double?, ResourceStatus) {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard status == KERN_SUCCESS, host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else {
            previousSwap = nil
            return (nil, .unavailable)
        }
        let (pages, overflow) = info.swapins.addingReportingOverflow(info.swapouts)
        guard !overflow else {
            previousSwap = nil
            return (nil, .unavailable)
        }
        defer { previousSwap = (pages, now) }
        guard let previousSwap else { return (nil, .measuring) }
        let value = SwapActivity.bytesPerSecond(previousPages: previousSwap.pages, currentPages: pages,
                                                pageSize: UInt64(pageSize), elapsed: now - previousSwap.time)
        return (value, value == nil ? .unavailable : .fresh)
    }

    private func thermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .unknown
        }
    }
}
