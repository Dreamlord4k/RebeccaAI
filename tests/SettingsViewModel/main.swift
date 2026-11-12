import Foundation
import RebeccAICore

@main
struct SettingsViewModelChecks {
    @MainActor
    static func main() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/settings-viewmodel-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("settings.json")
        var settings = Settings()
        settings.model.chatTemperature = 0.55
        settings.historyRetention = .ninetyDays
        settings.userNames = ["Сэм", "Солнышко"]
        settings.siteAliases = [SiteAlias(name: "a=b", url: "https://example.com")]
        try JSONEncoder().encode(settings).write(to: file)

        let model = SettingsViewModel(storeFile: file, autoLoad: false)
        var applied: [Settings] = []
        model.onApplied = { applied.append($0) }
        model.start()
        for _ in 0..<500 {
            if !model.busy { break }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        precondition(applied.count == 1 && applied[0].model.chatTemperature == 0.55)
        precondition(model.historyRetention == .ninetyDays)
        precondition(model.aliasEntries.contains { $0.name == "a=b" })
        let migrated = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))
        precondition(migrated.userNames == nil && !model.addressMigrationPending)
        let store = MemoryStore(file: root.appendingPathComponent("memory.json"))
        let memory = try await store.load()
        precondition(memory.migrationComplete && Set(memory.records.map(\.text)) == Set(["Сэм", "Солнышко"]))
        print("PASS: settings addresses migrated before legacy field cleared")

        model.aliasEntries = [AliasEntry(name: "a=b", url: "https://example.com/a=b")]
        await model.save()
        let saved = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))
        precondition(saved.effectiveSiteAliases.contains { $0.name == "a=b" && $0.url == "https://example.com/a=b" })
        let failureRoot = root.appendingPathComponent("failure")
        try FileManager.default.createDirectory(at: failureRoot, withIntermediateDirectories: true)
        let failureFile = failureRoot.appendingPathComponent("settings.json")
        try JSONEncoder().encode(settings).write(to: failureFile)
        try Data("corrupt".utf8).write(to: failureRoot.appendingPathComponent("memory.json"))
        let failureModel = SettingsViewModel(storeFile: failureFile, autoLoad: false)
        await failureModel.load()
        let untouched = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: failureFile))
        precondition(untouched.userNames == ["Сэм", "Солнышко"] && failureModel.addressMigrationPending && failureModel.readOnly)
        precondition(failureModel.message.contains("Не удалось перенести"))
        print("PASS: failed migration retains legacy settings")

        let invalidFile = root.appendingPathComponent("invalid-settings.json")
        var invalidSettings = settings
        invalidSettings.liveliness = 99
        try JSONEncoder().encode(invalidSettings).write(to: invalidFile)
        let invalidModel = SettingsViewModel(storeFile: invalidFile, autoLoad: false)
        await invalidModel.load()
        precondition(!invalidModel.addressMigrationPending && !invalidModel.readOnly)
        invalidModel.draft.liveliness = 2
        await invalidModel.save()
        let repaired = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: invalidFile))
        precondition(repaired.userNames == nil)
        print("PASS: invalid settings cannot reintroduce migrated legacy addresses")

        // S7.02: the save path canonicalizes, validates and blocks a conflicting
        // hotkey without touching the stored file.
        let hotkeyFile = root.appendingPathComponent("hotkey-settings.json")
        try JSONEncoder().encode(Settings()).write(to: hotkeyFile)
        let hotkeyModel = SettingsViewModel(storeFile: hotkeyFile, autoLoad: false)
        await hotkeyModel.load()
        hotkeyModel.draft.hotkeys.clipboard = "⌃⌥K"
        hotkeyModel.validateHotkey = { _ in nil }
        await hotkeyModel.save()
        var hotkeySaved = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: hotkeyFile))
        precondition(hotkeySaved.hotkeys.clipboard == "Control+Option+K" && hotkeySaved.hotkeys.enabled)

        hotkeyModel.draft.hotkeys.clipboard = "Control+Option+L"
        hotkeyModel.validateHotkey = { _ in "Комбинация занята." }
        await hotkeyModel.save()
        let afterRejected = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: hotkeyFile))
        precondition(hotkeyModel.errors.contains("hotkeys.clipboard"))
        precondition(hotkeyModel.message == "Комбинация занята.")
        precondition(afterRejected.hotkeys.clipboard == "Control+Option+K")

        hotkeyModel.validateHotkey = nil
        hotkeyModel.draft.hotkeys.clipboard = "T"
        await hotkeyModel.save()
        let afterInvalid = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: hotkeyFile))
        precondition(hotkeyModel.errors.contains("hotkeys.clipboard"))
        precondition(afterInvalid.hotkeys.clipboard == "Control+Option+K")

        hotkeyModel.draft.hotkeys.enabled = false
        hotkeyModel.draft.hotkeys.clipboard = ""
        await hotkeyModel.save()
        hotkeySaved = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: hotkeyFile))
        precondition(!hotkeySaved.hotkeys.enabled && hotkeySaved.hotkeys.clipboard.isEmpty)
        print("PASS: hotkey save canonicalizes and rejects invalid/conflicting combinations")

        // C2.07 retention: save forever as nil, and preview/confirm through the UI model.
        model.historyRetention = .sevenDays
        await model.save()
        let sevenDays = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))
        precondition(sevenDays.historyRetention == .sevenDays)
        model.historyRetention = .forever
        await model.save()
        let forever = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))
        precondition(forever.historyRetention == nil)
        model.historyRetention = .sevenDays
        model.retentionPreviewHandler = { _ in
            RetentionCleanupPreview(count: 2, bytes: 1024, sessionIDs: [])
        }
        model.retentionCleanupHandler = { _ in
            RetentionCleanupResult(deletedSessionIDs: [UUID(), UUID()],
                                   skippedCorruptSessionIDs: [], failedSessionIDs: [],
                                   freedBytes: 1024, remainingSessionCount: 1)
        }
        await model.requestRetentionCleanup()
        precondition(model.retentionConfirmation && model.retentionPreview?.count == 2)
        await model.confirmRetentionCleanup()
        precondition(model.retentionMessage.contains("Удалено чатов: 2"))
        print("PASS: retention setting and cleanup preview/confirmation")

        // The old 8192 default is bumped to 16384 once; the marker prevents a
        // later explicit 8192 from being overwritten again.
        let migrationFile = root.appendingPathComponent("context-migration.json")
        var oldContext = Settings()
        oldContext.model.contextTokens = 8192
        oldContext.contextDefaultMigratedTo16k = nil
        try JSONEncoder().encode(oldContext).write(to: migrationFile)
        let migrationModel = SettingsViewModel(storeFile: migrationFile, autoLoad: false)
        await migrationModel.load()
        let migratedContext = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: migrationFile))
        precondition(migrationModel.contextTokens == "16384")
        precondition(migratedContext.model.contextTokens == 16384)
        precondition(migratedContext.contextDefaultMigratedTo16k == true)
        var explicitOld = migratedContext
        explicitOld.model.contextTokens = 8192
        try JSONEncoder().encode(explicitOld).write(to: migrationFile)
        let explicitModel = SettingsViewModel(storeFile: migrationFile, autoLoad: false)
        await explicitModel.load()
        precondition(explicitModel.contextTokens == "8192")
        print("PASS: legacy 8192 context migrates to 16k once")

        // A fresh 16384 file with no marker gets the marker on first load, so a
        // later explicit 8192 is not migrated again.
        let freshFile = root.appendingPathComponent("fresh-context.json")
        var fresh = Settings()
        fresh.model.contextTokens = 16384
        fresh.contextDefaultMigratedTo16k = nil
        try JSONEncoder().encode(fresh).write(to: freshFile)
        let freshModel = SettingsViewModel(storeFile: freshFile, autoLoad: false)
        await freshModel.load()
        let afterFirstLoad = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: freshFile))
        precondition(afterFirstLoad.contextDefaultMigratedTo16k == true)
        precondition(afterFirstLoad.model.contextTokens == 16384)
        freshModel.contextTokens = "8192"
        await freshModel.save()
        let explicit = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: freshFile))
        precondition(explicit.model.contextTokens == 8192)
        precondition(explicit.contextDefaultMigratedTo16k == true)
        let reloaded = SettingsViewModel(storeFile: freshFile, autoLoad: false)
        await reloaded.load()
        precondition(reloaded.contextTokens == "8192")
        print("PASS: explicit 8192 after fresh 16k is preserved")
        print("PASS: settings apply after load and aliases with equals survive editing")
    }
}
