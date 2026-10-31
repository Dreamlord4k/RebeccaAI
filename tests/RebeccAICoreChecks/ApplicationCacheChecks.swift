import Foundation
import RebeccAICore

private final class CatalogLoads: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func snapshot(_ directories: [URL]) -> ApplicationCatalogSnapshot {
        lock.lock(); value += 1; lock.unlock()
        return ApplicationCatalog.snapshot(directories: directories)
    }
    func count() -> Int { lock.lock(); defer { lock.unlock() }; return value }
}
func applicationCacheChecks() async -> [(String, Bool)] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/catalog-cache-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    do {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        func add(_ name: String) throws {
            let app = root.appendingPathComponent("\(name).app/Contents")
            try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.\(name)", "CFBundleName": name, "CFBundlePackageType": "APPL"], format: .xml, options: 0)
            try data.write(to: app.appendingPathComponent("Info.plist"))
        }
        try add("Alpha")
        let loads = CatalogLoads(), cache = ApplicationCatalogCache(directories: [root], load: { loads.snapshot($0) })
        let first = await cache.find(named: "Alpha")
        let second = await cache.find(named: "Alpha")
        let reused = loads.count() == 1 && first.candidates.count == 1 && second.candidates.count == 1
        try add("Beta")
        let updated = await cache.find(named: "Beta")
        return [("application catalog reuses snapshot and invalidates on directory change", reused && loads.count() == 2 && updated.candidates.count == 1)]
    } catch { return [("application catalog cache fixture: \(error)", false)] }
}
