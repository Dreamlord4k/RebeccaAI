import Foundation

public struct BrowserHistoryResult: Sendable {
    public let candidates: [TargetCandidate]
    public let unavailable: Bool
    public init(candidates: [TargetCandidate], unavailable: Bool) {
        self.candidates = candidates; self.unavailable = unavailable
    }
}

public protocol BrowserHistoryPort: Sendable {
    func findWebsites(named name: String) async -> BrowserHistoryResult
}
