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
    return [
        ("daily uses local calendar date", utc == "notes/daily/1970-01-01.md" && west == "notes/daily/1969-12-31.md"),
        ("daily needs vault configuration", missing),
        ("daily rejects parent traversal", !DailyTarget.validFolder("notes/../outside")),
        ("home is resolved locally", DailyTarget.resolveHome("~/note.md", home: URL(fileURLWithPath: "/test/home")) == "/test/home/note.md"),
    ]
}
