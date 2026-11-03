import AppKit
import RebeccAICore
import UniformTypeIdentifiers

struct DesktopFileAdapter: DesktopFilePort {
    private static let deniedHandlers = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.apple.ScriptEditor2",
        "com.apple.Automator", "com.apple.installer",
    ]

    @MainActor func openFile(at path: String) async throws {
        let url = URL(fileURLWithPath: path)
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isExecutableKey])
        if values?.isExecutable == true {
            throw DesktopFileError.unsafeType("у файла выставлен исполняемый бит")
        }
        if let type = values?.contentType {
            let denied: [UTType] = [.executable, .script, .application, .bundle, .diskImage, .package]
            if denied.contains(where: { type.conforms(to: $0) }) {
                throw DesktopFileError.unsafeType("система определяет тип как исполняемый")
            }
        }
        guard let application = NSWorkspace.shared.urlForApplication(toOpen: url) else {
            throw DesktopFileError.unavailable
        }
        if let identifier = Bundle(url: application)?.bundleIdentifier,
           Self.deniedHandlers.contains(identifier) {
            throw DesktopFileError.unsafeType("обработчик \(identifier) может выполнить файл")
        }
        _ = try await NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
    }

    @MainActor func revealInFinder(at path: String) async throws {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
