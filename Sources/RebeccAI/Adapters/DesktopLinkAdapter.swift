import AppKit
import RebeccAICore

struct DesktopLinkAdapter: DesktopLinkPort {
    @MainActor func openApplication(bundleID: String) async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw DesktopLinkError.applicationNotFound
        }
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
    @MainActor func openURL(_ url: URL) async throws {
        _ = try await NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
    }
}
