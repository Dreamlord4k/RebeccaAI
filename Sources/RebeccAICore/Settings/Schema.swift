import Foundation

public struct Settings: Codable, Equatable, Sendable {
    // Version policy: add new fields with decodeIfPresent/defaults and keep old
    // files readable; bump schemaVersion only for a breaking migration. A future
    // version is loaded read-only and is never overwritten.
    public static let currentVersion = 1
    public var schemaVersion = currentVersion
    public var liveliness = 2
    public var showOverFullscreen = false
    public var quiet = QuietSettings()
    public var obsidian = ObsidianSettings()
    public var model = ModelSettings()
    public var hotkeys = HotkeySettings()
    public var energy = EnergySettings()
    public var allowReadOnlyShellWithoutConfirmation = false
    public var generatedPhrases = false
    public var conversationPersonaEnabled: Bool? = nil
    public var browserHistoryEnabled: Bool? = nil
    public var characterId: String? = nil
    public var userNames: [String]? = nil
    public var siteAliases: [SiteAlias]? = nil

    public init() {}

    public func validationErrors() -> [String] {
        var errors: [String] = []
        if schemaVersion != Self.currentVersion { errors.append("schemaVersion") }
        if !(0...4).contains(liveliness) { errors.append("liveliness") }
        if quiet.bundleIds.count > 100 || quiet.bundleIds.contains(where: { $0.isEmpty || $0.count > 200 }) {
            errors.append("quiet.bundleIds")
        }
        if let names = userNames, names.count > 20 || names.contains(where: { $0.isEmpty || $0.count > 80 || $0.contains(where: \.isNewline) }) {
            errors.append("userNames")
        }
        if let aliases = siteAliases {
            let keys = aliases.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            if aliases.count > 100 || Set(keys).count != keys.count || aliases.contains(where: {
                $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.name.count > 100 ||
                (try? DesktopLinkAction.validatedURL($0.url)) == nil
            }) { errors.append("siteAliases") }
        }
        if !obsidian.vaultPath.isEmpty && !obsidian.vaultPath.hasPrefix("/") { errors.append("obsidian.vaultPath") }
        if !obsidian.vaultPath.isEmpty && obsidian.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("obsidian.vaultName")
        }
        if obsidian.vaultPath.isEmpty && !obsidian.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("obsidian.vaultPath")
        }
        if obsidian.vaultName.count > 200 { errors.append("obsidian.vaultName") }
        if !DailyTarget.validFolder(obsidian.dailyFolder) { errors.append("obsidian.dailyFolder") }
        if model.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.name.count > 100 {
            errors.append("model.name")
        }
        if !model.chatTemperature.isFinite || !(0...2).contains(model.chatTemperature) { errors.append("model.chatTemperature") }
        if !model.actionTemperature.isFinite || !(0...2).contains(model.actionTemperature) { errors.append("model.actionTemperature") }
        if !(2048...32768).contains(model.contextTokens) { errors.append("model.contextTokens") }
        if !(30...3600).contains(model.idleSeconds) { errors.append("model.idleSeconds") }
        if !AgentLimits.timeoutRange.contains(model.requestTimeoutSeconds) { errors.append("model.requestTimeoutSeconds") }
        if !AgentLimits.timeoutRange.contains(model.toolTimeoutSeconds) { errors.append("model.toolTimeoutSeconds") }
        if !(1...32768).contains(model.numPredict) { errors.append("model.numPredict") }
        if hotkeys.clipboard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hotkeys.clipboard.count > 100 {
            errors.append("hotkeys.clipboard")
        }
        return errors
    }

    public func normalized() -> Settings {
        var result = self
        var seen = Set<String>()
        result.quiet.bundleIds = quiet.bundleIds.filter { seen.insert($0).inserted }
        if let names = userNames {
            var unique = Set<String>()
            result.userNames = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && unique.insert($0.lowercased()).inserted }
        }
        return result
    }
}

public struct QuietSettings: Codable, Equatable, Sendable {
    public var enabled = true
    public var fullscreen = true
    public var bundleIds = [
        "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac",
        "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
        "org.videolan.vlc", "com.apple.QuickTimePlayerX", "com.colliderli.iina", "com.valvesoftware.steam",
    ]
    public init() {}
}

public struct ObsidianSettings: Codable, Equatable, Sendable {
    public var vaultPath = ""
    public var vaultName = ""
    public var dailyFolder = ""
    public init() {}
    private enum CodingKeys: String, CodingKey { case vaultPath, vaultName, dailyFolder }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        vaultPath = try values.decode(String.self, forKey: .vaultPath)
        vaultName = try values.decode(String.self, forKey: .vaultName)
        dailyFolder = try values.decodeIfPresent(String.self, forKey: .dailyFolder) ?? ""
    }
}

public struct ModelSettings: Codable, Equatable, Sendable {
    public var name = "qwen3:8b"
    public var temperature = 0.4
    public var chatTemperature = 0.7
    public var actionTemperature = 0.1
    public var contextTokens = 8192
    public var idleSeconds = 300
    public var requestTimeoutSeconds = AgentLimits.defaultTimeoutSeconds
    public var toolTimeoutSeconds = AgentLimits.defaultTimeoutSeconds
    public var numPredict = 512
    public init() {}
    private enum CodingKeys: String, CodingKey { case name, temperature, chatTemperature, actionTemperature, contextTokens, idleSeconds, requestTimeoutSeconds, toolTimeoutSeconds, numPredict }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        temperature = try values.decode(Double.self, forKey: .temperature)
        chatTemperature = try values.decodeIfPresent(Double.self, forKey: .chatTemperature) ?? temperature
        actionTemperature = try values.decodeIfPresent(Double.self, forKey: .actionTemperature) ?? temperature
        contextTokens = try values.decode(Int.self, forKey: .contextTokens)
        idleSeconds = try values.decode(Int.self, forKey: .idleSeconds)
        requestTimeoutSeconds = try values.decodeIfPresent(Int.self, forKey: .requestTimeoutSeconds) ?? AgentLimits.defaultTimeoutSeconds
        toolTimeoutSeconds = try values.decodeIfPresent(Int.self, forKey: .toolTimeoutSeconds) ?? AgentLimits.defaultTimeoutSeconds
        numPredict = try values.decodeIfPresent(Int.self, forKey: .numPredict) ?? 512
    }
}

public struct HotkeySettings: Codable, Equatable, Sendable {
    public var clipboard = "CommandOrControl+Shift+Space"
    public init() {}
}

public struct EnergySettings: Codable, Equatable, Sendable {
    public var enabled = true
    public init() {}
}
