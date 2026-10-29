import Foundation
import RebeccAICore

func settingsStoreChecks() async -> [(String, Bool)] {
    guard let root = ProcessInfo.processInfo.environment["REBECCAI_CHECK_DIR"] else {
        return [("settings test directory configured", false)]
    }
    let dir = URL(fileURLWithPath: root).appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("settings.json")
        let store = SettingsStore(file: file)
        let first = try await store.load()
        let a: Settings = { var value = Settings(); value.liveliness = 1; return value }()
        let b: Settings = { var value = Settings(); value.liveliness = 4; return value }()
        async let saveA: Void = store.save(a)
        async let saveB: Void = store.save(b)
        _ = try await (saveA, saveB)
        let restarted = try await SettingsStore(file: file).load()
        let serialized = restarted == .ready(a) || restarted == .ready(b)

        let corrupt = Data("{broken".utf8)
        try corrupt.write(to: file, options: .atomic)
        let recoveryStore = SettingsStore(file: file)
        let recovery = try await recoveryStore.load()
        var backupPreserved = false
        if case let .recovered(settings, backup) = recovery {
            backupPreserved = settings == Settings() && (try? Data(contentsOf: backup)) == corrupt
            try await recoveryStore.save(settings)
        }

        var future = Settings(); future.schemaVersion = 2
        let futureData = try JSONEncoder().encode(future)
        try futureData.write(to: file, options: .atomic)
        let futureStore = SettingsStore(file: file)
        let futureResult = try await futureStore.load()
        var blocked = false
        do { try await futureStore.save(Settings()) } catch SettingsStoreError.unsupportedVersion(2) { blocked = true }
        let futurePreserved = (try Data(contentsOf: file)) == futureData

        let conflictStore = SettingsStore(file: dir.appendingPathComponent("conflict.json"))
        _ = try await conflictStore.load()
        try Data("external".utf8).write(to: dir.appendingPathComponent("conflict.json"))
        var conflict = false
        do { try await conflictStore.save(Settings()) } catch SettingsStoreError.changedOnDisk { conflict = true }

        let parentFile = dir.appendingPathComponent("not-a-directory")
        try Data().write(to: parentFile)
        let failedStore = SettingsStore(file: parentFile.appendingPathComponent("settings.json"))
        _ = try await failedStore.load()
        var writeFailed = false
        do { try await failedStore.save(Settings()) } catch { writeFailed = true }
        return [
            ("missing settings use defaults", first == .ready(Settings())),
            ("concurrent saves persist valid settings across restart", serialized),
            ("corrupt settings preserved in backup", backupPreserved),
            ("future version is read-only", futureResult == .unsupportedVersion(2) && blocked && futurePreserved),
            ("external changes prevent overwrite", conflict),
            ("write errors are reported", writeFailed),
        ]
    } catch {
        fputs("Settings store check error: \(error)\n", stderr)
        return [("settings store checks completed", false)]
    }
}
