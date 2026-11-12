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

        // Old files without historyRetention remain readable and mean forever.
        let legacyFile = dir.appendingPathComponent("legacy.json")
        var legacyObject = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(Settings())
        ) as! [String: Any]
        legacyObject.removeValue(forKey: "historyRetention")
        legacyObject.removeValue(forKey: "planning")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        try legacyData.write(to: legacyFile, options: .atomic)
        let legacyResult = try await SettingsStore(file: legacyFile).load()
        var legacyOK = false
        if case let .ready(settings) = legacyResult {
            legacyOK = settings.historyRetention == nil
                && settings.planning.morningHour == 12
                && settings.planning.reviewHour == 23
                && settings.planning.soundEnabled
        }

        // A new retention value survives save/load.
        let retentionFile = dir.appendingPathComponent("retention.json")
        let retentionStore = SettingsStore(file: retentionFile)
        _ = try await retentionStore.load()
        var withRetention = Settings()
        withRetention.historyRetention = .thirtyDays
        try await retentionStore.save(withRetention)
        let retentionReload = try await SettingsStore(file: retentionFile).load()
        let retentionOK = retentionReload == .ready(withRetention.normalized())

        var invalid = Settings(); invalid.liveliness = 5; invalid.model.name = "custom-model"
        let invalidData = try JSONEncoder().encode(invalid)
        try invalidData.write(to: file, options: .atomic)
        let invalidStore = SettingsStore(file: file)
        let invalidResult = try await invalidStore.load()
        var invalidPreserved = false
        if case let .invalid(loaded, errors) = invalidResult, errors == ["liveliness"] {
            let unchanged = try Data(contentsOf: file) == invalidData
            invalidPreserved = loaded.liveliness == 5 && loaded.model.name == "custom-model" && unchanged
            var fixed = loaded; fixed.liveliness = 2
            try await invalidStore.save(fixed)
            let fixedReload = try await SettingsStore(file: file).load()
            invalidPreserved = invalidPreserved && fixedReload == .ready(fixed.normalized())
        }

        let corrupt = Data("{broken".utf8)
        var wrongType = try JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as! [String: Any]
        wrongType["liveliness"] = "invalid"
        var model = wrongType["model"] as! [String: Any]
        model["name"] = "custom-model"
        wrongType["model"] = model
        let wrongTypeData = try JSONSerialization.data(withJSONObject: wrongType)
        try wrongTypeData.write(to: file, options: .atomic)
        let wrongTypeStore = SettingsStore(file: file)
        let wrongTypeResult = try await wrongTypeStore.load()
        var wrongTypePreserved = false
        if case let .invalid(settings, errors) = wrongTypeResult {
            let unchanged = try Data(contentsOf: file) == wrongTypeData
            wrongTypePreserved = settings.model.name == "custom-model" && errors.contains("liveliness") &&
                unchanged
        }
        wrongType["liveliness"] = NSNull()
        model["contextTokens"] = "invalid"
        wrongType["model"] = model
        var quiet = wrongType["quiet"] as! [String: Any]
        quiet["bundleIds"] = [123]
        wrongType["quiet"] = quiet
        let multipleData = try JSONSerialization.data(withJSONObject: wrongType)
        try multipleData.write(to: file, options: .atomic)
        let multipleResult = try await SettingsStore(file: file).load()
        var multiplePreserved = false
        if case let .invalid(settings, errors) = multipleResult {
            let unchanged = try Data(contentsOf: file) == multipleData
            multiplePreserved = settings.model.name == "custom-model" && errors.count == 3 && unchanged
        }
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
            ("default context is 16384", Settings().model.contextTokens == 16384),
            ("old settings without retention mean forever", legacyOK),
            ("retention setting survives save and reload", retentionOK),
            ("concurrent saves persist valid settings across restart", serialized),
            ("invalid field preserves other settings and can be fixed", invalidPreserved),
            ("wrong field type preserves valid settings and original", wrongTypePreserved),
            ("null and nested invalid fields preserve unrelated settings", multiplePreserved),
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
