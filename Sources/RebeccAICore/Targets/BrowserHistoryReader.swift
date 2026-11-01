import Foundation
import SQLite3

/// Searches local browser databases only after the user explicitly enables history.
public struct BrowserHistoryReader: BrowserHistoryPort {
    private let homeDirectory: URL
    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) { self.homeDirectory = homeDirectory }
    public func findWebsites(named name: String) async -> BrowserHistoryResult {
        await Task.detached { Self.search(name, home: homeDirectory) }.value
    }

    private static func search(_ name: String, home: URL) -> BrowserHistoryResult {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 200 else { return BrowserHistoryResult(candidates: [], unavailable: false) }
        let support = home.appendingPathComponent("Library/Application Support")
        let chrome = support.appendingPathComponent("Google/Chrome")
        let firefox = support.appendingPathComponent("Firefox/Profiles")
        var databases: [(URL, String, String)] = []
        var unavailable = false
        func profiles(_ root: URL, accept: (String) -> Bool, file: String, source: String, sql: String) {
            do {
                let folders = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                for folder in folders where accept(folder.lastPathComponent) {
                    let database = folder.appendingPathComponent(file)
                    if FileManager.default.fileExists(atPath: database.path) { databases.append((database, source, sql)) }
                }
            } catch {
                if FileManager.default.fileExists(atPath: root.path) { unavailable = true }
            }
        }
        profiles(chrome, accept: { $0 == "Default" || $0.hasPrefix("Profile ") }, file: "History", source: "Chrome", sql: "SELECT url, coalesce(title, '') FROM urls ORDER BY last_visit_time DESC LIMIT 5000")
        profiles(firefox, accept: { _ in true }, file: "places.sqlite", source: "Firefox", sql: "SELECT url, coalesce(title, '') FROM moz_places ORDER BY last_visit_date DESC LIMIT 5000")
        let safari = home.appendingPathComponent("Library/Safari/History.db")
        if FileManager.default.fileExists(atPath: safari.path) {
            databases.append((safari, "Safari", "SELECT i.url, coalesce(v.title, '') FROM history_items i JOIN history_visits v ON v.history_item = i.id ORDER BY v.visit_time DESC LIMIT 5000"))
        }
        var candidates: [TargetCandidate] = []
        var seen = Set<String>()
        for (file, source, sql) in databases {
            var db: OpaquePointer?
            let uri = file.absoluteString + "?immutable=1"
            guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else {
                if let db { sqlite3_close(db) }
                unavailable = true; continue
            }
            defer { sqlite3_close(db) }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { unavailable = true; continue }
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW, candidates.count < 5 {
                guard let raw = sqlite3_column_text(statement, 0) else { continue }
                let address = String(cString: raw)
                let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
                guard address.count <= 2048, title.count <= 512,
                      let url = try? DesktopLinkAction.validatedURL(address),
                      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                      parts.query == nil, parts.fragment == nil,
                      title.localizedCaseInsensitiveContains(query) || (parts.host?.localizedCaseInsensitiveContains(query) ?? false),
                      seen.insert(address).inserted else { continue }
                candidates.append(TargetCandidate(id: address, label: title.isEmpty ? (parts.host ?? source) : title,
                    kind: .website, source: .browserHistory, address: address))
            }
        }
        return BrowserHistoryResult(candidates: candidates, unavailable: unavailable)
    }
}
