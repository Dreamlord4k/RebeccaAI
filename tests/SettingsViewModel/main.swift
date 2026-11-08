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
        precondition(untouched.userNames == ["Сэм", "Солнышко"] && failureModel.addressMigrationPending)
        precondition(failureModel.message.contains("Не удалось перенести"))
        print("PASS: failed migration retains legacy settings")
        print("PASS: settings apply after load and aliases with equals survive editing")
    }
}
