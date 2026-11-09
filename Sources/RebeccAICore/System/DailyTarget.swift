import Darwin
import Foundation

public enum DailyTarget {
    /// Broad route signal for a daily-note request. Tool selection stays with
    /// the model; this only decides whether the daily capability is relevant.
    public static func isDailyRequest(_ text: String) -> Bool {
        let value = text.lowercased()
        // "daily.txt" and "daily/note.md" name a file, not the daily note.
        if value.range(of: #"daily(?:\.[a-z0-9]{1,8}\b|/)"#, options: .regularExpression) != nil {
            return false
        }
        return value.contains("daily") || value.contains("ежедневн") || value.contains("дневник")
            || (value.contains("сегодня") && value.contains("заметк"))
    }

    /// A daily write with no explicit content or extra action can run without
    /// the model. Content markers fall back to the model, not to a phrase list.
    public static func isSimpleDailyCreation(_ text: String) -> Bool {
        let value = text.lowercased()
        guard !["напиши", "текст", "содержим", "\"", "«", ":", "\n"].contains(where: { value.contains($0) }) else {
            return false
        }
        return isDailyRequest(text)
    }

    /// Create the configured daily folder component by component without
    /// following a symlink outside the vault.
    public static func ensureFolder(relativePath: String, settings: ObsidianSettings) throws {
        let folder = (relativePath as NSString).deletingLastPathComponent
        guard !folder.isEmpty else { return }
        guard validFolder(folder) else { throw ObsidianError.invalidFile }
        let root = try FileTarget.resolve(settings.vaultPath, allowDirectory: true)
        guard root.isDirectory else { throw ObsidianError.unconfigured }
        let prefix = root.resolvedPath == "/" ? "/" : root.resolvedPath + "/"
        var current = root
        for component in folder.split(separator: "/") {
            try Task.checkCancellation()
            let candidate = URL(fileURLWithPath: current.resolvedPath)
                .appendingPathComponent(String(component)).path
            if FileManager.default.fileExists(atPath: candidate) {
                let existing = try FileTarget.resolve(candidate, allowDirectory: true)
                guard existing.isDirectory else { throw ObsidianError.invalidFile }
                current = existing
            } else {
                let fd = open(current.resolvedPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
                guard fd >= 0 else { throw WriteTextError.io(errno) }
                defer { close(fd) }
                var info = stat()
                guard fstat(fd, &info) == 0,
                      UInt64(info.st_dev) == current.device,
                      UInt64(info.st_ino) == current.inode else { throw ObsidianError.invalidFile }
                if mkdirat(fd, String(component), 0o700) != 0 && errno != EEXIST {
                    throw WriteTextError.io(errno)
                }
                let created = try FileTarget.resolve(candidate, allowDirectory: true)
                guard created.isDirectory else { throw ObsidianError.invalidFile }
                current = created
            }
            guard current.resolvedPath == root.resolvedPath || current.resolvedPath.hasPrefix(prefix) else {
                throw ObsidianError.outsideVault
            }
        }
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
