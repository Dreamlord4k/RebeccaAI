import Foundation

enum AppStoragePaths {
    static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    static let native = support.appending(path: "RebeccAI/Native")
    static func file(_ name: String) -> URL { native.appending(path: name) }
}
