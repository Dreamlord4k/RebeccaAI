import Foundation

enum AppStoragePaths {
    static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]

    static var native: URL {
        if let gallery = ProcessInfo.processInfo.environment["REBECCAI_GALLERY_DIR"], !gallery.isEmpty {
            return URL(fileURLWithPath: gallery, isDirectory: true)
        }
        if CommandLine.arguments.contains("--ui-gallery") {
            return FileManager.default.temporaryDirectory.appendingPathComponent("RebeccAI/Gallery", isDirectory: true)
        }
        return support.appending(path: "RebeccAI/Native")
    }

    static func file(_ name: String) -> URL { native.appending(path: name) }
}
