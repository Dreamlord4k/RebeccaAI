import Foundation
import RebeccAICore

func dailyTargetChecks() -> [(String, Bool)] {
    var settings = ObsidianSettings()
    settings.vaultPath = "/tmp/vault"
    settings.vaultName = "Test"
    settings.dailyFolder = "notes/daily"
    let date = Date(timeIntervalSince1970: 0)
    let utc = try? DailyTarget.relativePath(settings: settings, now: date, timeZone: TimeZone(secondsFromGMT: 0)!)
    let west = try? DailyTarget.relativePath(settings: settings, now: date, timeZone: TimeZone(secondsFromGMT: -3600)!)
    var missing = false
    do { _ = try DailyTarget.relativePath(settings: nil) } catch ObsidianError.unconfigured { missing = true } catch {}
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/daily-\(UUID().uuidString)")
    let vault = base.appendingPathComponent("vault"), outside = base.appendingPathComponent("outside")
    var symlinkRejected = false
    do {
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("escape"), withDestinationURL: outside)
        settings.vaultPath = vault.path
        do { _ = try DailyTarget.absolutePath(relative: "escape/note.md", settings: settings) }
        catch ObsidianError.outsideVault { symlinkRejected = true }
    } catch {}
    try? FileManager.default.removeItem(at: base)
    let folderBase = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/daily-folder-\(UUID().uuidString)")
    let folderVault = folderBase.appendingPathComponent("vault")
    let folderOutside = folderBase.appendingPathComponent("outside")
    var folderCreated = false, folderEscapeRejected = false
    do {
        try FileManager.default.createDirectory(at: folderVault, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folderOutside, withIntermediateDirectories: true)
        var folderSettings = ObsidianSettings()
        folderSettings.vaultPath = folderVault.path
        folderSettings.vaultName = "Test"
        folderSettings.dailyFolder = "notes/daily"
        try DailyTarget.ensureFolder(relativePath: "notes/daily/note.md", settings: folderSettings)
        folderCreated = FileManager.default.fileExists(atPath: folderVault.appendingPathComponent("notes/daily").path)
        try FileManager.default.createSymbolicLink(at: folderVault.appendingPathComponent("escape"),
                                                   withDestinationURL: folderOutside)
        folderSettings.dailyFolder = "escape/daily"
        do { try DailyTarget.ensureFolder(relativePath: "escape/daily/note.md", settings: folderSettings) }
        catch ObsidianError.outsideVault {
            folderEscapeRejected = !FileManager.default.fileExists(atPath: folderOutside.appendingPathComponent("daily").path)
        }
    } catch {}
    try? FileManager.default.removeItem(at: folderBase)
    return [
        ("daily route recognizes natural daily requests",
         ["Создай daily", "запиши в дневник", "создай заметку на сегодня", "создай ежедневную заметку"]
            .allSatisfy(DailyTarget.isDailyRequest)),
        ("daily route ignores unrelated notes",
         !DailyTarget.isDailyRequest("Создай заметку о встрече") && !DailyTarget.isDailyRequest("запиши сегодня погоду")),
        ("daily file literal stays generic",
         !DailyTarget.isDailyRequest("Создай daily.txt в /tmp")
            && !DailyTarget.isDailyRequest("Открой daily/note.md")
            && !ToolPlan.names(for: "Создай daily.txt в /tmp").contains("daily_note")),
        ("simple daily creation excludes content requests",
         DailyTarget.isSimpleDailyCreation("Создай daily")
            && DailyTarget.isSimpleDailyCreation("Создай сегодняшнюю заметку")
            && !DailyTarget.isSimpleDailyCreation("Создай daily, напиши привет")
            && !DailyTarget.isSimpleDailyCreation("Создай daily: привет")),
        ("daily plan uses daily_note",
         ToolPlan.names(for: "Создай daily").contains("daily_note")
            && !ToolPlan.names(for: "Создай daily").contains("write_text")),
        ("daily creates configured nested folder", folderCreated),
        ("daily folder creation refuses symlink escape", folderEscapeRejected),
        ("daily uses local calendar date", utc == "notes/daily/1970-01-01.md" && west == "notes/daily/1969-12-31.md"),
        ("daily needs vault configuration", missing),
        ("daily rejects parent traversal", !DailyTarget.validFolder("notes/../outside")),
        ("home is resolved locally", DailyTarget.resolveHome("~/note.md", home: URL(fileURLWithPath: "/test/home")) == "/test/home/note.md"),
        ("daily refuses symlink escape", symlinkRejected),
    ]
}
