import Foundation

public struct ActiveApplication: Equatable, Sendable {
    public let bundleID: String?
    public init(bundleID: String?) { self.bundleID = bundleID }

    public func isQuiet(in settings: QuietSettings) -> Bool {
        guard settings.enabled, let bundleID, !bundleID.isEmpty else { return false }
        return settings.bundleIds.contains(bundleID)
    }
}
