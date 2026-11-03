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
        let alphaInfo = root.appendingPathComponent("Alpha.app/Contents/Info.plist")
        let alphaData = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.Alpha", "CFBundleName": "AlphaTwo", "CFBundlePackageType": "APPL"], format: .xml, options: 0)
        try alphaData.write(to: alphaInfo)
        let renamed = await cache.find(named: "AlphaTwo")
        try add("Beta")
        let updated = await cache.find(named: "Beta")
        let missing = root.appendingPathComponent("blocked")
        try Data("not a directory".utf8).write(to: missing)
        let negativeLoads = CatalogLoads()
        let negative = ApplicationCatalogCache(directories: [missing], negativeCacheSeconds: 0.02, load: { negativeLoads.snapshot($0) })
        _ = await negative.find(named: "Anything")
        _ = await negative.find(named: "Anything")
        let negativeCached = negativeLoads.count() == 1
        try await Task.sleep(nanoseconds: 40_000_000)
        _ = await negative.find(named: "Anything")
        let negativeRetried = negativeLoads.count() == 2
        let finder = ApplicationCatalog.scan(directories: [URL(fileURLWithPath: "/System/Library/CoreServices")], matching: "Finder")
        let finderFound = finder.candidates.contains { $0.label == "Finder" && $0.bundleIdentifier == "com.apple.finder" }
        return [("application catalog refreshes an updated bundle and negative cache",
                 reused && loads.count() >= 3 && renamed.candidates.first?.label == "AlphaTwo" && updated.candidates.count == 1 && negativeCached && negativeRetried),
                ("Finder is found in CoreServices without launching it", finderFound)]
    } catch { return [("application catalog cache fixture: \(error)", false)] }
}
