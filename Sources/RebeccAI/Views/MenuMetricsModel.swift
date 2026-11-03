import Foundation
import RebeccAICore

@MainActor
final class MenuMetricsModel: ObservableObject {
    @Published var cpu = "Загрузка…"
    @Published var memory = "Загрузка…"
    @Published var thermal = "Загрузка…"
    @Published var disk = "Загрузка…"
    @Published var gpu = "Нет данных"
    @Published var gpuDetail = "Общая загрузка GPU"
    @Published var ollama: HUDOllamaStatus = .checking
    @Published var history = HUDHistory()
    @Published var cpuRatio: Double?
    @Published var memoryRatio: Double?
    @Published var diskRatio: Double?

    private var task: Task<Void, Never>?
    private let system = SystemAdapter()
    private let gpuProvider: any GPUProviding
    private var previousCPU: [UInt32]?
    private var diskAt: TimeInterval = -.infinity
    private var powerAt: TimeInterval = -.infinity
    private var sampledAt: TimeInterval?
    private var onBattery: Bool?
    private var energySaving = true

    init(gpuProvider: any GPUProviding = IORegistryGPUProvider()) {
        self.gpuProvider = gpuProvider
    }

    func start(energySaving: Bool, status: @escaping @MainActor () async -> HUDOllamaStatus) {
        self.energySaving = energySaving
        guard task == nil else { return }
        previousCPU = nil; sampledAt = nil; diskAt = -.infinity; history.reset(); ollama = .checking; gpu = "Нет данных"
        task = Task { [weak self] in
            var statusAt: TimeInterval = -.infinity
            while !Task.isCancelled {
                self?.refresh()
                let now = ProcessInfo.processInfo.systemUptime
                let conserve = EnergyPolicy.conserving(enabled: self?.energySaving ?? true, onBattery: self?.onBattery)
                if now - statusAt >= (conserve ? 30 : 15) {
                    statusAt = now
                    let result = await status()
                    guard !Task.isCancelled else { return }
                    self?.ollama = result
                }
                let interval = EnergyPolicy.menuInterval(enabled: self?.energySaving ?? true, onBattery: self?.onBattery)
                do { try await Task.sleep(for: .seconds(interval)) } catch { break }
            }
        }
    }
    func stop() {
        task?.cancel(); task = nil; previousCPU = nil; sampledAt = nil; history.reset()
        gpu = "Нет данных"; gpuDetail = "Общая загрузка GPU"
    }

    private func refresh() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - powerAt >= 30 { onBattery = system.batteryInfo().onBattery; powerAt = now }
        let interval = EnergyPolicy.menuInterval(enabled: energySaving, onBattery: onBattery)
        if let sampledAt, EnergyPolicy.needsReset(elapsed: now - sampledAt, interval: interval) {
            previousCPU = nil
            history.reset()
        }
        sampledAt = now
        let ticks = system.cpuTicks()
        let value = previousCPU.flatMap { old in ticks.flatMap { SystemParsing.cpuPercent(before: old, after: $0) } }
        previousCPU = ticks
        cpu = value.map { String(format: "%.0f%%", $0) } ?? "Измеряем…"
        cpuRatio = value.map { min(1, max(0, $0 / 100)) }
        let total = Int64(exactly: ProcessInfo.processInfo.physicalMemory)
        if let used = system.memoryUsage(), let total, total > 0 {
            memory = "Занято \(format(used)) из \(format(total))"
            memoryRatio = min(1, max(0, Double(used) / Double(total)))
        } else { memory = "Недоступно"; memoryRatio = nil }
        let gpuSample = gpuProvider.sample()
        if let value = gpuSample.value {
            gpu = String(format: "%.0f%%", value)
            gpuDetail = "Общая загрузка GPU (IORegistry)"
        } else {
            gpu = "Нет данных"
            gpuDetail = gpuSample.unavailableReason ?? "Источник GPU недоступен"
        }
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "Нормальное"
        case .fair: thermal = "Повышенное"
        case .serious: thermal = "Высокое"
        case .critical: thermal = "Критическое"
        @unknown default: thermal = "Недоступно"
        }
        if now - diskAt >= 30 {
            diskAt = now
            let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
            if let capacity = volume?.volumeTotalCapacity, let available = volume?.volumeAvailableCapacity, capacity > 0 {
                let used = max(0, capacity - available)
                disk = "\(format(Int64(used))) из \(format(Int64(capacity))) (\(Int(Double(used) / Double(capacity) * 100))%)"
                diskRatio = min(1, max(0, Double(used) / Double(capacity)))
            } else { disk = "Недоступно"; diskRatio = nil }
        }
        history.append(HUDSample(time: now, cpu: cpuRatio, memory: memoryRatio, disk: diskRatio))
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }
}
