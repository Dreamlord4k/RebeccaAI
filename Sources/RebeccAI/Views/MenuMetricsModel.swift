import Combine
import Foundation
import RebeccAICore

@MainActor
final class MenuMetricsModel: ObservableObject {
    @Published var modelCPU = "нет данных"
    @Published var modelMemory = "нет данных"
    @Published var modelAttribution = "CPU модели"
    @Published var modelDetail = "Процесс выбранной модели не определён"
    @Published var serviceText = "не проверен"
    @Published var modelText = "не проверена"
    private var modelSampler = ModelProcessSampler()
    private weak var modelServices: ToolServices?
    private var modelRefresh = false
    private var serverAvailable=false

    func refreshModel(services: ToolServices) async {
        guard !modelRefresh else { return }
        modelRefresh = true; defer { modelRefresh = false }
        modelServices = services
        let status = await services.modelStatus()
        serverAvailable = status == .loaded || status == .unloaded
        switch status {
        case .loaded: serviceText = "онлайн (проверено)"; modelText = "загружена (проверено)"
        case .unloaded: serviceText = "онлайн (проверено)"; modelText = "выгружена (проверено)"
        case .offline: serviceText = "недоступен"; modelText = "нет данных"
        case .unknown, .checking: serviceText = "нет данных"; modelText = "нет данных"
        }
        applyModel()
    }
    private func applyModel() {
        guard let services = modelServices, serverAvailable else {
            modelCPU = "нет данных"; modelMemory = "нет данных"; modelAttribution = "CPU модели"
            modelDetail = "Процесс выбранной модели не определён"; return
        }
        guard !services.lastLoadedModels.isEmpty else {
            modelCPU="нет данных"; modelMemory="нет данных"; modelAttribution="CPU модели"
            modelDetail="При последней проверке Ollama не держала модели в памяти."; return
        }
        let sample = modelSampler.sample(models:services.lastLoadedModels,selectedName:services.settings?.model.name,inventoryCurrent:false)
        modelCPU = sample.cpuStatus == .fresh ? sample.cpuPercent.map { String(format:"%.1f%%",$0) } ?? "нет данных" : "нет данных"
        modelMemory = sample.memoryStatus == .fresh ? sample.footprintBytes.map { ByteCountFormatter.string(fromByteCount:Int64(clamping:$0),countStyle:.memory) } ?? "нет данных" : "нет данных"
        modelAttribution = sample.label == "Ollama суммарно" ? "CPU Ollama суммарно" : "CPU модели"
        modelDetail = sample.detail
    }
    @Published var appCPU = "…"
    @Published var appMemory = "…"
    @Published var cpu = "…"
    @Published var memory = "…"
    @Published var thermal = "—"
    @Published var disk = "—"
    @Published var gpu = "—"
    @Published var memoryPressure = "—"
    @Published var swap = "…"
    @Published var history = HUDHistory()
    @Published var cpuRatio: Double?
    @Published var memoryRatio: Double?
    @Published var gpuRatio: Double?
    @Published var diskRatio: Double?
    @Published var appCPURatio: Double?
    @Published var appMemoryRatio: Double?

    private let sampler: ResourceSampler
    private var subscription: AnyCancellable?

    init(sampler: ResourceSampler) {
        self.sampler = sampler
    }

    func start(energySaving: Bool) {
        sampler.setEnergySaving(energySaving)
        sampler.start()
        sampler.setHUDVisible(true)
        subscription = sampler.$output.sink { [weak self] output in
            guard let output else { return }
            self?.apply(output)
        }
    }

    func stop() {
        modelSampler = ModelProcessSampler()
        subscription?.cancel()
        subscription = nil
        sampler.setHUDVisible(false)
        history.reset()
        appCPU = "…"; appMemory = "…"
        appCPURatio = nil; appMemoryRatio = nil
        cpu = "…"; memory = "…"; memoryRatio = nil
        thermal = "—"; disk = "—"; diskRatio = nil
        gpu = "—"; gpuRatio = nil
        memoryPressure = "—"; swap = "…"
    }

    private func apply(_ output: ResourceOutput) {
        applyModel()
        appCPU = percent(output.appCPU)
        appCPURatio = output.appCPU.value.map { min(1, max(0, $0 / 100)) }
        appMemory = bytes(output.appMemory)
        let total = Int64(exactly: ProcessInfo.processInfo.physicalMemory)
        appMemoryRatio = output.appMemory.value.flatMap { value in
            total.flatMap { $0 > 0 ? min(1, max(0, value / Double($0))) : nil }
        }

        cpu = percent(output.systemCPU)
        cpuRatio = output.systemCPU.value.map { min(1, max(0, $0 / 100)) }
        memory = systemMemory(output.systemMemory, total: total)
        memoryRatio = output.systemMemory.value.flatMap { value in
            total.flatMap { $0 > 0 ? min(1, max(0, value / Double($0))) : nil }
        }

        gpu = percent(output.gpu)
        gpuRatio = output.gpu.value.map { min(1, max(0, $0 / 100)) }
        thermal = thermalText(output.thermal.thermalLevel ?? .unknown)
        memoryPressure = pressureText(output.memoryPressure)
        swap = swapText(output.swap)

        if let used = output.diskUsedBytes, let capacity = output.diskTotalBytes, capacity > 0 {
            disk = "\(format(used)) из \(format(capacity)) (\(Int(Double(used) / Double(capacity) * 100))%)"
            diskRatio = min(1, max(0, Double(used) / Double(capacity)))
        } else {
            disk = "—"
            diskRatio = nil
        }

        history.append(HUDSample(time: output.timestamp,
                                 cpu: cpuRatio, memory: memoryRatio, disk: diskRatio,
                                 appCPU: appCPURatio, appMemory: appMemoryRatio,
                                 gpu: gpuRatio))
    }

    private func percent(_ snapshot: ResourceSnapshot) -> String {
        switch snapshot.status {
        case .fresh: return snapshot.value.map { String(format: "%.1f%%", $0) } ?? "—"
        case .measuring: return "…"
        case .notRunning, .stale, .unavailable: return "—"
        }
    }

    private func bytes(_ snapshot: ResourceSnapshot) -> String {
        switch snapshot.status {
        case .fresh: return snapshot.value.map { format(Int64($0)) } ?? "—"
        case .measuring: return "…"
        case .notRunning, .stale, .unavailable: return "—"
        }
    }

    private func systemMemory(_ snapshot: ResourceSnapshot, total: Int64?) -> String {
        guard let used = snapshot.value else { return "—" }
        if let total { return "\(format(Int64(used))) / \(format(total))" }
        return format(Int64(used))
    }

    private func pressureText(_ snapshot: ResourceSnapshot) -> String {
        guard let value = snapshot.value else { return "—" }
        if value >= 0.6 { return "Критическое" }
        if value >= 0.35 { return "Повышенное" }
        return "Нормальное"
    }

    private func swapText(_ snapshot: ResourceSnapshot) -> String {
        switch snapshot.status {
        case .fresh:
            return snapshot.value.map { String(format: "%.1f МиБ/с", $0 / 1_048_576) } ?? "—"
        case .measuring: return "…"
        case .notRunning, .stale, .unavailable: return "—"
        }
    }

    private func thermalText(_ level: ThermalLevel) -> String {
        switch level {
        case .nominal: return "Нормальное"
        case .fair: return "Повышенное"
        case .serious: return "Высокое"
        case .critical: return "Критическое"
        case .unknown: return "—"
        }
    }

    private func format(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 МБ" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }
}
