import AppKit
import RebeccAICore

struct DesktopFileAdapter: DesktopFilePort {
    @MainActor func openFile(at path: String) async throws {
        _ = try await NSWorkspace.shared.open(URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration())
    }
    @MainActor func revealInFinder(at path: String) async throws {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
