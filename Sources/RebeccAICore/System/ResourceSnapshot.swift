import Foundation

/// One measured value with provenance. HUD and I1 only render snapshots; they do
/// not create their own sampling loops.
public enum ResourceKind: String, CaseIterable, Sendable {
    case cpu, memory, gpu, temperature, memoryPressure, swap
}

public enum ResourceUnit: String, Sendable {
    case percent, bytes, bytesPerSecond, ratio, thermalState
}

public enum ResourceAttribution: String, Sendable {
    /// Rebecca's own process tree: UI/mascot plus its child workers.
    case app
    /// Ollama runners; shared with other clients and therefore not added to app.
    case sharedBackend
    /// Whole-Mac value; never presented as Rebecca's own usage.
    case system
}

public enum ResourceStatus: String, Sendable {
    case measuring, fresh, stale, unavailable, notRunning
}

public struct ResourceSnapshot: Equatable, Sendable {
    public let kind: ResourceKind
    public let value: Double?
    public let unit: ResourceUnit
    public let timestamp: TimeInterval
    public let source: String
    public let attribution: ResourceAttribution
    public let status: ResourceStatus
    public let detail: String?
    public let thermalLevel: ThermalLevel?

    public init(kind: ResourceKind, value: Double?, unit: ResourceUnit, timestamp: TimeInterval,
                source: String, attribution: ResourceAttribution, status: ResourceStatus,
                detail: String? = nil, thermalLevel: ThermalLevel? = nil) {
        self.kind = kind
        self.value = value
        self.unit = unit
        self.timestamp = timestamp
        self.source = source
        self.attribution = attribution
        self.status = status
        self.detail = detail
        self.thermalLevel = thermalLevel
    }

    /// A missing value is not zero: keep the reason and the provenance.
    public static func unavailable(_ kind: ResourceKind, unit: ResourceUnit, timestamp: TimeInterval,
                                   source: String, attribution: ResourceAttribution,
                                   detail: String) -> ResourceSnapshot {
        ResourceSnapshot(kind: kind, value: nil, unit: unit, timestamp: timestamp, source: source,
                         attribution: attribution, status: .unavailable, detail: detail)
    }
}
