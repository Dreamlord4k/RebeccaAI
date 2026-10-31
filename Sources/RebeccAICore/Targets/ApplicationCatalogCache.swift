import Foundation

public actor ApplicationCatalogCache {
    private struct Stamp: Equatable {
        let path: String
        let modified: Date?
        let device: UInt64?
        let inode: UInt64?
        let permissions: UInt16?
    }
    private let directories: [URL]
    private let load: @Sendable ([URL]) -> ApplicationCatalogSnapshot
    private var cached: (stamps: [Stamp], snapshot: ApplicationCatalogSnapshot)?

    public init(directories: [URL], load: @escaping @Sendable ([URL]) -> ApplicationCatalogSnapshot = ApplicationCatalog.snapshot) {
        self.directories = directories
        self.load = load
    }

    public func find(named name: String) -> ApplicationCatalogResult {
        let before = stamps()
        if let cached, cached.stamps == before { return cached.snapshot.matching(name) }
        let snapshot = load(directories)
        let after = stamps()
        cached = before == after && snapshot.inaccessibleDirectories.isEmpty ? (after, snapshot) : nil
        return snapshot.matching(name)
    }

    private func stamps() -> [Stamp] {
        directories.map { url in
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            return Stamp(path: url.path, modified: attrs?[.modificationDate] as? Date,
                         device: (attrs?[.systemNumber] as? NSNumber)?.uint64Value,
                         inode: (attrs?[.systemFileNumber] as? NSNumber)?.uint64Value,
                         permissions: (attrs?[.posixPermissions] as? NSNumber)?.uint16Value)
        }
    }
}
