import AppKit
import RebeccAICore

struct ApplicationTargetAdapter: ApplicationTargetPort {
    func findApplications(named name: String) async -> ApplicationCatalogResult {
        let roots = [URL(fileURLWithPath: "/Applications"),
                     URL(fileURLWithPath: "/System/Applications"),
                     URL(fileURLWithPath: "/System/Applications/Utilities"),
                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        return await Task.detached { ApplicationCatalog.scan(directories: roots, matching: name) }.value
    }

    @MainActor func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus {
        guard candidate.kind == .application, let expectedID = candidate.bundleIdentifier else {
            throw DesktopLinkError.invalidBundleID
        }
        let target = try FileTarget.resolve(candidate.address, allowDirectory: true)
        let identity = "\(target.resolvedPath)#\(target.device):\(target.inode)"
        guard target.isDirectory, candidate.id == identity,
              Bundle(url: URL(fileURLWithPath: target.resolvedPath))?.bundleIdentifier == expectedID else {
            throw DesktopFileError.changed
        }
        try target.revalidate()
        let application = try await NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: target.resolvedPath), configuration: NSWorkspace.OpenConfiguration())
        return ApplicationLaunchStatus(processID: application.processIdentifier, isActive: application.isActive)
    }
}
