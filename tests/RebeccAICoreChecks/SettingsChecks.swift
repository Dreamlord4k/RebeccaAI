import Foundation
import RebeccAICore

func settingsChecks() -> [(String, Bool)] {
    let defaults = Settings()
    let roundTrip = (try? JSONEncoder().encode(defaults)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    var invalid = defaults
    invalid.schemaVersion = 2
    invalid.liveliness = 5
    invalid.model.temperature = .nan
    invalid.model.contextTokens = 2047
    invalid.model.idleSeconds = 3601
    invalid.model.name = " "
    invalid.obsidian.vaultPath = "relative/path"
    invalid.obsidian.vaultName = String(repeating: "x", count: 201)
    invalid.hotkeys.clipboard = ""
    invalid.quiet.bundleIds = Array(repeating: "x", count: 101)
    var boundary = defaults
    boundary.liveliness = 0
    boundary.model.temperature = 2
    boundary.model.contextTokens = 32768
    boundary.model.idleSeconds = 30
    boundary.quiet.bundleIds = ["a", "a", "A"]
    return [
        ("settings defaults are valid and safe", defaults.validationErrors().isEmpty && !defaults.showOverFullscreen
            && !defaults.allowReadOnlyShellWithoutConfirmation && !defaults.generatedPhrases),
        ("settings round trip preserves values", roundTrip == defaults),
        ("invalid settings identify each field", Set(invalid.validationErrors()) == Set([
            "schemaVersion", "liveliness", "model.temperature", "model.contextTokens", "model.idleSeconds",
            "model.name", "obsidian.vaultPath", "obsidian.vaultName", "hotkeys.clipboard", "quiet.bundleIds",
        ])),
        ("boundary settings accepted", boundary.validationErrors().isEmpty),
        ("bundle identifiers deduplicate case sensitively", boundary.normalized().quiet.bundleIds == ["a", "A"]),
        ("missing fields do not silently become defaults", (try? JSONDecoder().decode(Settings.self, from: Data("{}".utf8))) == nil),
    ]
}
