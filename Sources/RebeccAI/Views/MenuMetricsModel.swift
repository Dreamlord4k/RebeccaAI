import Foundation
import RebeccAICore

@MainActor
final class MenuMetricsModel: ObservableObject {
    @Published var cpu = "Загрузка…"
    @Published var memory = "Загрузка…"
    @Published var thermal = "Загрузка…"
    @Published var disk = "Загрузка…"
    @Published var incoming = "Измеряем…"
    @Published var outgoing = "Измеряем…"

    private var task: Task<Void, Never>?
    private let system = SystemAdapter()
    private let network = NetworkCountersAdapter()
    private var previousCPU: [UInt32]?
    private var previousNetwork: NetworkCounters?
    private var diskAt: TimeInterval = -.infinity
    private var powerAt: TimeInterval = -.infinity
    private var onBattery: Bool?
    private var energySaving = true

    func start(energySaving: Bool) {
        self.energySaving = energySaving
        guard task == nil else { return }
        previousCPU = nil; previousNetwork = nil; diskAt = -.infinity
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                let interval = EnergyPolicy.menuInterval(enabled: self?.energySaving ?? true, onBattery: self?.onBattery)
                do { try await Task.sleep(for: .seconds(interval)) } catch { break }
            }
        }
    }
    func stop() { task?.cancel(); task = nil; previousCPU = nil; previousNetwork = nil }

    private func refresh() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - powerAt >= 30 { onBattery = system.batteryInfo().onBattery; powerAt = now }
        let ticks = system.cpuTicks()
        let value = previousCPU.flatMap { old in ticks.flatMap { SystemParsing.cpuPercent(before: old, after: $0) } }
        previousCPU = ticks
        cpu = value.map { String(format: "%.0f%%", $0) } ?? "Измеряем…"
        let total = Int64(exactly: ProcessInfo.processInfo.physicalMemory)
        if let used = system.memoryUsage(), let total, total > 0 {
            memory = "Занято \(format(used)) из \(format(total))"
        } else { memory = "Недоступно" }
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
            } else { disk = "Недоступно" }
        }
        let counters = network.read(now: now)
        let rate = previousNetwork.flatMap { old in counters.flatMap { NetworkRate.between(old, $0) } }
        previousNetwork = counters
        incoming = rate.map { String(format: "%.1f Мбит/с", $0.incomingMbps) } ?? (counters == nil ? "Недоступно" : "Измеряем…")
        outgoing = rate.map { String(format: "%.1f Мбит/с", $0.outgoingMbps) } ?? (counters == nil ? "Недоступно" : "Измеряем…")
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }
}
