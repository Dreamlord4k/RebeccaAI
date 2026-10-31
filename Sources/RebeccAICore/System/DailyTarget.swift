import Foundation

public enum DailyTarget {
    public static func resolveHome(_ path: String, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        if path == "~" { return home.path }
        guard path.hasPrefix("~/") else { return path }
        return home.appendingPathComponent(String(path.dropFirst(2))).path
    }

    public static func validFolder(_ folder: String) -> Bool {
        if folder.isEmpty { return true }
        return folder.count <= 1024 && !folder.hasPrefix("/") && !folder.utf8.contains(0) &&
            !folder.split(separator: "/", omittingEmptySubsequences: false).contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    public static func relativePath(settings: ObsidianSettings?, now: Date = Date(), timeZone: TimeZone = .current) throws -> String {
        guard let settings, !settings.vaultPath.isEmpty,
              !settings.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ObsidianError.unconfigured }
        guard validFolder(settings.dailyFolder) else { throw ObsidianError.invalidFile }
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.calendar = Calendar(identifier: .gregorian)
        date.timeZone = timeZone
        date.dateFormat = "yyyy-MM-dd"
        let file = date.string(from: now) + ".md"
        return settings.dailyFolder.isEmpty ? file : settings.dailyFolder + "/" + file
    }
}
