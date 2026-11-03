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

        model.aliasEntries = [AliasEntry(name: "a=b", url: "https://example.com/a=b")]
        await model.save()
        let saved = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))
        precondition(saved.effectiveSiteAliases.contains { $0.name == "a=b" && $0.url == "https://example.com/a=b" })
        print("PASS: settings apply after load and aliases with equals survive editing")
    }
}
