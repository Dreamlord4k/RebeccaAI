import Combine
import Foundation
import RebeccAICore

@MainActor
final class MenuMetricsModel: ObservableObject {
    @Published var appCPU = "Измеряем…"
    @Published var appMemory = "Измеряем…"
    @Published var appGPU = "Недоступно"
    @Published var appCPUDetail = "Процессы Ребекки"
    @Published var appMemoryDetail = "Сумма footprint процессов"
    @Published var appGPUDetail = "Нет process-attributed источника GPU"
    @Published var appCPURatio: Double?
    @Published var appMemoryRatio: Double?
    @Published var cpu = "Измеряем…"          // system CPU
    @Published var memory = "Измеряем…"       // system memory
    @Published var thermal = "Недоступно"
    @Published var thermalDetail = "Тепловое состояние"
    @Published var disk = "Недоступно"
    @Published var gpu = "Нет данных"
    @Published var gpuDetail = "Общая загрузка GPU"
    @Published var memoryPressure = "Недоступно"
    @Published var swap = "Измеряем…"
    @Published var modelCPU = "Нет данных"
    @Published var modelRAM = "Нет данных"
    @Published var modelMemoryEstimate = ""
    @Published var modelProcessDetail = "Процесс выбранной модели не определён"
    @Published var ollama: HUDOllamaStatus = .checking
    @Published var history = HUDHistory()
    @Published var cpuRatio: Double?
    @Published var memoryRatio: Double?
    @Published var diskRatio: Double?

    private let sampler: ResourceSampler
    private var statusTask: Task<Void, Never>?
    private var subscription: AnyCancellable?
    private var energySaving = true

    init(sampler: ResourceSampler) {
        self.sampler = sampler
    }

    func start(energySaving: Bool, status: @escaping @MainActor () async -> HUDOllamaStatus) {
        self.energySaving = energySaving
        sampler.setEnergySaving(energySaving)
        sampler.start()
        sampler.setHUDVisible(true)
        subscription = sampler.$output.sink { [weak self] output in
            guard let output else { return }
            self?.apply(output)
        }
        guard statusTask == nil else { return }
        statusTask = Task { [weak self] in
            var statusAt: TimeInterval = -.infinity
            while !Task.isCancelled {
                let now = ProcessInfo.processInfo.systemUptime
                let conserve = EnergyPolicy.conserving(enabled: self?.energySaving ?? true,
                                                       onBattery: self?.sampler.output?.onBattery)
                if now - statusAt >= (conserve ? 30 : 15) {
                    statusAt = now
                    let result = await status()
                    guard !Task.isCancelled else { return }
                    self?.ollama = result
                }
                do { try await Task.sleep(for: .seconds(conserve ? 5 : 3)) } catch { break }
            }
        }
    }

    func stop() {
        statusTask?.cancel()
        statusTask = nil
        subscription?.cancel()
        subscription = nil
        sampler.setHUDVisible(false)
        history.reset()
        appCPU = "Измеряем…"; appMemory = "Измеряем…"
        appCPURatio = nil; appMemoryRatio = nil
        appGPU = "Недоступно"; appGPUDetail = "Нет process-attributed источника GPU"
        cpu = "Измеряем…"; memory = "Измеряем…"; memoryRatio = nil
        thermal = "Недоступно"; disk = "Недоступно"; diskRatio = nil
        gpu = "Нет данных"; gpuDetail = "Общая загрузка GPU"
        memoryPressure = "Недоступно"; swap = "Измеряем…"
        modelCPU = "Нет данных"; modelRAM = "Нет данных"; modelMemoryEstimate = ""
        modelProcessDetail = "Процесс выбранной модели не определён"
    }

    private func apply(_ output: ResourceOutput) {
        appCPU = percent(output.appCPU)
        appCPURatio = output.appCPU.value.map { min(1, max(0, $0 / 100)) }
        appCPUDetail = output.appCPU.detail ?? "Процессы Ребекки"
        appMemory = bytes(output.appMemory)
        let total = Int64(exactly: ProcessInfo.processInfo.physicalMemory)
        appMemoryRatio = output.appMemory.value.flatMap { value in
            total.flatMap { $0 > 0 ? min(1, max(0, value / Double($0))) : nil }
        }
        appMemoryDetail = output.appMemory.detail ?? "Сумма footprint процессов"

        cpu = percent(output.systemCPU)
        cpuRatio = output.systemCPU.value.map { min(1, max(0, $0 / 100)) }
        memory = systemMemory(output.systemMemory, total: total)
        memoryRatio = output.systemMemory.value.flatMap { value in
            total.flatMap { $0 > 0 ? min(1, max(0, value / Double($0))) : nil }
        }

        gpu = percent(output.gpu)
        gpuDetail = output.gpu.detail ?? "Общая загрузка GPU"
        thermal = thermalText(output.thermal.thermalLevel ?? .unknown)
        thermalDetail = output.thermal.detail ?? "Тепловое состояние"
        memoryPressure = pressureText(output.memoryPressure)
        swap = swapText(output.swap)

        modelCPU = percent(output.modelCPU)
        modelRAM = bytes(output.modelMemory)
        if let size = output.modelLoadedBytes, let vram = output.modelVRAMBytes {
            modelMemoryEstimate = "Ollama: \(format(Int64(size))) · VRAM: \(format(Int64(vram)))"
        } else {
            modelMemoryEstimate = ""
        }
        modelProcessDetail = output.modelDetail

        if let used = output.diskUsedBytes, let capacity = output.diskTotalBytes, capacity > 0 {
            disk = "\(format(used)) из \(format(capacity)) (\(Int(Double(used) / Double(capacity) * 100))%)"
            diskRatio = min(1, max(0, Double(used) / Double(capacity)))
        } else {
            disk = "Недоступно"
            diskRatio = nil
        }

        history.append(HUDSample(time: output.timestamp,
                                 cpu: cpuRatio, memory: memoryRatio, disk: diskRatio,
                                 appCPU: appCPURatio, appMemory: appMemoryRatio))
    }

    private func percent(_ snapshot: ResourceSnapshot) -> String {
        switch snapshot.status {
        case .fresh: return snapshot.value.map { String(format: "%.1f%%", $0) } ?? "Недоступно"
        case .measuring: return "Измеряем…"
        case .notRunning: return "Не запущено"
        case .stale: return "Устарело"
        case .unavailable: return "Недоступно"
        }
    }

    private func bytes(_ snapshot: ResourceSnapshot) -> String {
        switch snapshot.status {
        case .fresh: return snapshot.value.map { format(Int64($0)) } ?? "Недоступно"
        case .measuring: return "Измеряем…"
        case .notRunning: return "Не запущено"
        case .stale: return "Устарело"
        case .unavailable: return "Недоступно"
        }
    }

    private func systemMemory(_ snapshot: ResourceSnapshot, total: Int64?) -> String {
        guard let used = snapshot.value else { return "Недоступно" }
        if let total { return "Занято \(format(Int64(used))) из \(format(total))" }
        return format(Int64(used))
    }

    private func pressureText(_ snapshot: ResourceSnapshot) -> String {
        guard let value = snapshot.value else {
            return snapshot.status == .unavailable ? "Недоступно" : "Измеряем…"
        }
        if value >= 0.6 { return "Критическое" }
        if value >= 0.35 { return "Повышенное" }
        return "Нормальное"
    }

    private func swapText(_ snapshot: ResourceSnapshot) -> String {
        switch snapshot.status {
        case .measuring: return "Измеряем…"
        case .unavailable, .notRunning, .stale: return "Недоступно"
        case .fresh:
            return snapshot.value.map { String(format: "%.1f МиБ/с", $0 / 1_048_576) } ?? "Недоступно"
        }
    }

    private func thermalText(_ level: ThermalLevel) -> String {
        switch level {
        case .nominal: return "Нормальное"
        case .fair: return "Повышенное"
        case .serious: return "Высокое"
        case .critical: return "Критическое"
        case .unknown: return "Недоступно"
        }
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }
}
