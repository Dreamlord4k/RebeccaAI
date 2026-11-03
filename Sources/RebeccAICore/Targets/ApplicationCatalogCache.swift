import Foundation

public actor ApplicationCatalogCache {
    private struct Stamp: Equatable {
        let path: String
        let modified: Date?
        let device: UInt64?
        let inode: UInt64?
        let permissions: UInt16?
        let bundles: String
    }
    private let directories: [URL]
    private let load: @Sendable ([URL]) -> ApplicationCatalogSnapshot
    private let negativeCacheSeconds: TimeInterval
    private var cached: (stamps: [Stamp], snapshot: ApplicationCatalogSnapshot, expires: Date)?

    public init(directories: [URL], negativeCacheSeconds: TimeInterval = 5,
                load: @escaping @Sendable ([URL]) -> ApplicationCatalogSnapshot = ApplicationCatalog.snapshot) {
        self.directories = directories
        self.load = load
        self.negativeCacheSeconds = negativeCacheSeconds
    }

    public func find(named name: String) -> ApplicationCatalogResult {
        let before = stamps()
        let now = Date()
        if let cached, cached.stamps == before, now < cached.expires {
            return cached.snapshot.matching(name)
        }
        let snapshot = load(directories)
        let after = stamps()
        let expires = snapshot.inaccessibleDirectories.isEmpty
            ? Date.distantFuture
            : now.addingTimeInterval(max(0, negativeCacheSeconds))
        cached = before == after ? (after, snapshot, expires) : nil
        return snapshot.matching(name)
    }

    private func stamps() -> [Stamp] {
        directories.map { url in
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
            let bundles = entries.filter { $0.lowercased().hasSuffix(".app") }.sorted().map { name -> String in
                let app = url.appendingPathComponent(name)
                let contents = app.appendingPathComponent("Contents")
                let info = contents.appendingPathComponent("Info.plist")
                return [app, contents, info].map(Self.childStamp).joined(separator: ",")
            }.joined(separator: "|")
            return Stamp(path: url.path, modified: attrs?[.modificationDate] as? Date,
                         device: (attrs?[.systemNumber] as? NSNumber)?.uint64Value,
                         inode: (attrs?[.systemFileNumber] as? NSNumber)?.uint64Value,
                         permissions: (attrs?[.posixPermissions] as? NSNumber)?.uint16Value,
                         bundles: bundles)
        }
    }

    private static func childStamp(_ url: URL) -> String {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let inode = (attrs?[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        return "\(modified):\(size):\(inode)"
    }
}
