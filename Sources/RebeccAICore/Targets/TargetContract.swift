import Foundation

public enum TargetKind: String, Codable, Sendable {
    case website, application
}

public enum TargetSource: String, Codable, Sendable {
    case explicitInput, userAlias, applicationCatalog, browserHistory
}

public struct TargetCandidate: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let kind: TargetKind
    public let source: TargetSource
    public let address: String
    public let bundleIdentifier: String?

    public init(id: String, label: String, kind: TargetKind, source: TargetSource,
                address: String, bundleIdentifier: String? = nil) {
        self.id = id; self.label = label; self.kind = kind; self.source = source
        self.address = address; self.bundleIdentifier = bundleIdentifier
    }
}

public enum TargetFailure: String, Codable, Sendable {
    case notFound, accessDenied, unavailable, invalidInput, changed, launchFailed
}

public enum TargetResult: Equatable, Sendable {
    case needsClarification(requestID: UUID, candidates: [TargetCandidate])
    case dispatched(TargetCandidate)
    case launched(TargetCandidate, processID: Int32)
    case verified(TargetCandidate, property: String)
    case failed(TargetFailure, detail: String)
}
