import Foundation

public enum DailyTarget {
    public static func isSimpleTodayCreation(_ text: String) -> Bool {
        let pattern = #"^\s*(?:(?:пожалуйста|можешь)\s*,?\s*)*(?:создай|создать)\s+сегодняшнюю\s+заметку\s*[.!]?\s*$"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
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

    public static func absolutePath(relative: String, settings: ObsidianSettings) throws -> String {
        guard validFolder(relative), !relative.isEmpty else { throw ObsidianError.invalidFile }
        let root = try FileTarget.resolve(settings.vaultPath, allowDirectory: true)
        guard root.isDirectory else { throw ObsidianError.unconfigured }
        let candidate = URL(fileURLWithPath: root.resolvedPath).appendingPathComponent(relative)
        let parent = try FileTarget.resolve(candidate.deletingLastPathComponent().path, allowDirectory: true)
        let prefix = root.resolvedPath == "/" ? "/" : root.resolvedPath + "/"
        guard parent.resolvedPath == root.resolvedPath || parent.resolvedPath.hasPrefix(prefix) else { throw ObsidianError.outsideVault }
        try root.revalidate()
        try parent.revalidate()
        return URL(fileURLWithPath: parent.resolvedPath).appendingPathComponent(candidate.lastPathComponent).path
    }
}
