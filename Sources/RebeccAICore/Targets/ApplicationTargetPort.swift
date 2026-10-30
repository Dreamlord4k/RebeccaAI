import Foundation

public protocol ApplicationTargetPort: Sendable {
    func findApplications(named name: String) async -> ApplicationCatalogResult
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus
}

public struct ApplicationLaunchStatus: Equatable, Sendable {
    public let processID: Int32
    public let isActive: Bool

    public init(processID: Int32, isActive: Bool) {
        self.processID = processID
        self.isActive = isActive
    }
}
