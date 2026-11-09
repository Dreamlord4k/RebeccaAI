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
    invalid.model.requestTimeoutSeconds = 0
    invalid.model.toolTimeoutSeconds = 3601
    invalid.model.numPredict = 0
    invalid.model.numPredictChat = 0
    invalid.model.numPredictAction = 0
    invalid.model.topP = 2
    invalid.model.topK = 0
    invalid.model.name = " "
    invalid.obsidian.vaultPath = "relative/path"
    invalid.obsidian.vaultName = String(repeating: "x", count: 201)
    invalid.hotkeys.clipboard = ""
    invalid.quiet.bundleIds = Array(repeating: "x", count: 101)
    var boundary = defaults
    boundary.liveliness = 0
    boundary.model.temperature = 2
    boundary.model.contextTokens = 32768
    boundary.model.numPredict = 32768
    boundary.model.idleSeconds = 30
    boundary.quiet.bundleIds = ["a", "a", "A"]
    var named = defaults
    var legacyModel = defaults; legacyModel.model.name = "qwen3:8b"
    let legacyModelRoundTrip = (try? JSONEncoder().encode(legacyModel)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    var personaOff = defaults; personaOff.conversationPersonaEnabled = false
    let savedPersonaOff = (try? JSONEncoder().encode(personaOff)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    named.userNames = [" Syntax ", "syntax", "Арсений"]
    let normalizedNames = named.normalized().userNames == ["Syntax", "Арсений"]
    let savedNames = (try? JSONEncoder().encode(named)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }?.userNames == named.userNames
    var tooMany = defaults; tooMany.userNames = Array(repeating: "x", count: 21)
    let prompt = ConversationPrompt.system(speechStyle: "По делу", userName: "Арсений")
    var pair = defaults; pair.obsidian.vaultPath = "/tmp/vault"; pair.obsidian.vaultName = ""
    let vaultPairInvalid = pair.validationErrors().contains("obsidian.vaultName")
    var equalsAlias = defaults
    try? equalsAlias.setSiteAlias(name: "a=b", url: "https://example.com")
    let equalsRoundTrip = (try? JSONEncoder().encode(equalsAlias)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }?.effectiveSiteAliases.contains { $0.name == "a=b" } == true
    var aliases = defaults
    try? aliases.setSiteAlias(name: " ULearn ", url: "https://example.com")
    let replaced = aliases.effectiveSiteAliases == [SiteAlias(name: "ULearn", url: "https://example.com")]
    let saved = (try? JSONEncoder().encode(aliases)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    aliases.removeSiteAlias(name: "ulearn")
    var conflict = defaults
    conflict.siteAliases = [SiteAlias(name: "Test", url: "https://example.com"), SiteAlias(name: "test", url: "https://example.org")]
    let legacyJSON = (try? JSONEncoder().encode(defaults)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let legacy = legacyJSON.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    var oldSettings = legacyJSON ?? [:]
    var oldModel = oldSettings["model"] as? [String: Any] ?? [:]
    oldModel.removeValue(forKey: "requestTimeoutSeconds"); oldModel.removeValue(forKey: "toolTimeoutSeconds")
    oldSettings["model"] = oldModel
    let migrated = (try? JSONSerialization.data(withJSONObject: oldSettings)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    var legacyPredict = defaults; legacyPredict.model.numPredict = 1024
    let legacyPredictJSON = (try? JSONEncoder().encode(legacyPredict)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    var legacyPredictMutable = legacyPredictJSON
    var legacyPredictModel = legacyPredictMutable["model"] as? [String: Any] ?? [:]
    legacyPredictModel.removeValue(forKey: "numPredictChat"); legacyPredictModel.removeValue(forKey: "numPredictAction")
    legacyPredictMutable["model"] = legacyPredictModel
    let migratedPredict = (try? JSONSerialization.data(withJSONObject: legacyPredictMutable)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    var thinking = defaults; thinking.model.thinkingMode = .always; thinking.model.topP = nil; thinking.model.topK = 64
    let thinkingRoundTrip = (try? JSONEncoder().encode(thinking)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    var baseSettings = defaults
    baseSettings.model.temperature = 0.33
    let baseJSON = (try? JSONEncoder().encode(baseSettings)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    var baseMutable = baseJSON
    var baseModel = baseMutable["model"] as? [String: Any] ?? [:]
    baseModel.removeValue(forKey: "chatTemperature"); baseModel.removeValue(forKey: "actionTemperature")
    baseMutable["model"] = baseModel
    let baseFallback = (try? JSONSerialization.data(withJSONObject: baseMutable)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    var missingThinking = baseJSON
    var missingThinkingModel = missingThinking["model"] as? [String: Any] ?? [:]
    missingThinkingModel.removeValue(forKey: "thinkingMode")
    missingThinking["model"] = missingThinkingModel
    let defaultThinking = (try? JSONSerialization.data(withJSONObject: missingThinking))
        .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    let invalidURL = (try? aliases.setSiteAlias(name: "bad", url: "file:///tmp/a")) == nil
    return [
        ("site aliases migrate, persist, replace and remove", legacy?.effectiveSiteAliases.first?.url == "https://ulearn.me" && replaced && saved == Optional(aliasesWithSiteAlias()) && aliases.effectiveSiteAliases.isEmpty),
        ("site aliases reject conflicts and invalid URLs", conflict.validationErrors().contains("siteAliases") && invalidURL),
        ("vault path and name are validated as a pair", vaultPairInvalid),
        ("site alias names with equals survive a round trip", equalsRoundTrip),
        ("user names normalize and persist", normalizedNames && savedNames),
        ("user names have a limit and appear in prompt", tooMany.validationErrors().contains("userNames") && prompt.contains("Арсений")),
        ("settings defaults are valid and safe", defaults.validationErrors().isEmpty && !defaults.showOverFullscreen
            && !defaults.allowReadOnlyShellWithoutConfirmation),
        ("default model is gemma4 e4b", defaults.model.name == "gemma4:e4b" && defaults.model.topK == 64),
        ("conversation persona setting persists", savedPersonaOff?.conversationPersonaEnabled == false),
        ("explicit legacy model selection survives settings round trip", legacyModelRoundTrip?.model.name == "qwen3:8b"),
        ("settings round trip preserves values", roundTrip == defaults),
        ("old settings retain 120 second timeout defaults", migrated?.model.requestTimeoutSeconds == 120 && migrated?.model.toolTimeoutSeconds == 120),
        ("legacy numPredict migrates to chat and action limits", migratedPredict?.model.numPredictChat == 1024 && migratedPredict?.model.numPredictAction == 1024),
        ("thinking mode and sampling round trip", thinkingRoundTrip?.model.thinkingMode == .always
            && thinkingRoundTrip?.model.topP == nil && thinkingRoundTrip?.model.topK == 64),
        ("missing thinking mode migrates to auto without other loss",
         defaultThinking?.model.thinkingMode == .auto && defaultThinking?.model.name == defaults.model.name),
        ("legacy base temperature feeds missing chat and action temperatures", baseFallback?.model.chatTemperature == 0.33 && baseFallback?.model.actionTemperature == 0.33),
        ("invalid settings identify each field", Set(invalid.validationErrors()) == Set([
            "schemaVersion", "liveliness", "model.contextTokens", "model.idleSeconds",
            "model.name", "model.requestTimeoutSeconds", "model.toolTimeoutSeconds", "model.numPredict", "model.numPredictChat", "model.numPredictAction", "model.topP", "model.topK", "obsidian.vaultPath", "obsidian.vaultName", "hotkeys.clipboard", "quiet.bundleIds",
        ])),
        ("boundary settings accepted", boundary.validationErrors().isEmpty),
        ("bundle identifiers deduplicate case sensitively", boundary.normalized().quiet.bundleIds == ["a", "A"]),
        ("missing fields do not silently become defaults", (try? JSONDecoder().decode(Settings.self, from: Data("{}".utf8))) == nil),
    ]
}

private func aliasesWithSiteAlias() -> Settings {
    var settings = Settings()
    try? settings.setSiteAlias(name: " ULearn ", url: "https://example.com")
    return settings
}
