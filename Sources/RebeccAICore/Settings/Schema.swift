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
    public var planning = PlanningSettings()
    public var allowReadOnlyShellWithoutConfirmation = false
    public var conversationPersonaEnabled: Bool? = nil
    public var browserHistoryEnabled: Bool? = nil
    /// nil means "forever"; old settings files without this key stay readable.
    public var historyRetention: RetentionPeriod? = nil
    /// One-time bump from the old 8192 default to 16384; optional so old files
    /// and explicit 8192 choices remain readable.
    public var contextDefaultMigratedTo16k: Bool? = nil
    public var characterId: String? = nil
    public var userNames: [String]? = nil
    public var siteAliases: [SiteAlias]? = nil
    /// Rare verified facts in the bubble; opt-out without disabling liveliness.
    public var ambientFacts = true

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, liveliness, showOverFullscreen, quiet, obsidian, model
        case hotkeys, energy, planning, allowReadOnlyShellWithoutConfirmation
        case conversationPersonaEnabled, browserHistoryEnabled, historyRetention
        case contextDefaultMigratedTo16k
        case characterId, userNames, siteAliases, ambientFacts
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
        liveliness = try values.decode(Int.self, forKey: .liveliness)
        showOverFullscreen = try values.decode(Bool.self, forKey: .showOverFullscreen)
        quiet = try values.decode(QuietSettings.self, forKey: .quiet)
        obsidian = try values.decode(ObsidianSettings.self, forKey: .obsidian)
        model = try values.decode(ModelSettings.self, forKey: .model)
        hotkeys = try values.decode(HotkeySettings.self, forKey: .hotkeys)
        energy = try values.decode(EnergySettings.self, forKey: .energy)
        planning = try values.decodeIfPresent(PlanningSettings.self, forKey: .planning) ?? PlanningSettings()
        allowReadOnlyShellWithoutConfirmation = try values.decode(
            Bool.self, forKey: .allowReadOnlyShellWithoutConfirmation)
        conversationPersonaEnabled = try values.decodeIfPresent(Bool.self, forKey: .conversationPersonaEnabled)
        browserHistoryEnabled = try values.decodeIfPresent(Bool.self, forKey: .browserHistoryEnabled)
        historyRetention = try values.decodeIfPresent(RetentionPeriod.self, forKey: .historyRetention)
        contextDefaultMigratedTo16k = try values.decodeIfPresent(Bool.self, forKey: .contextDefaultMigratedTo16k)
        characterId = try values.decodeIfPresent(String.self, forKey: .characterId)
        userNames = try values.decodeIfPresent([String].self, forKey: .userNames)
        siteAliases = try values.decodeIfPresent([SiteAlias].self, forKey: .siteAliases)
        ambientFacts = try values.decodeIfPresent(Bool.self, forKey: .ambientFacts) ?? true
    }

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
        if !(0...23).contains(planning.morningHour) || !(0...23).contains(planning.reviewHour) {
            errors.append("planning.hours")
        }
        if planning.morningHour >= planning.reviewHour { errors.append("planning.order") }
        if !AgentLimits.timeoutRange.contains(model.requestTimeoutSeconds) { errors.append("model.requestTimeoutSeconds") }
        if !AgentLimits.timeoutRange.contains(model.toolTimeoutSeconds) { errors.append("model.toolTimeoutSeconds") }
        if !(1...32768).contains(model.numPredict) { errors.append("model.numPredict") }
        if !(1...32768).contains(model.numPredictChat) { errors.append("model.numPredictChat") }
        if !(1...32768).contains(model.numPredictAction) { errors.append("model.numPredictAction") }
        if let topP = model.topP, (!topP.isFinite || !(0...1).contains(topP)) { errors.append("model.topP") }
        if let topK = model.topK, !(1...200).contains(topK) { errors.append("model.topK") }
        if hotkeys.enabled {
            let raw = hotkeys.clipboard.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty || raw.count > 100 || (try? HotkeyShortcut.parse(raw)) == nil {
                errors.append("hotkeys.clipboard")
            }
        } else if hotkeys.clipboard.count > 100 {
            errors.append("hotkeys.clipboard")
        }
        return errors
    }

    public func normalized() -> Settings {
        var result = self
        var seen = Set<String>()
        result.quiet.bundleIds = quiet.bundleIds.filter { seen.insert($0).inserted }
        result.hotkeys.clipboard = hotkeys.clipboard.trimmingCharacters(in: .whitespacesAndNewlines)
        if hotkeys.enabled, let shortcut = try? HotkeyShortcut.parse(result.hotkeys.clipboard) {
            result.hotkeys.clipboard = shortcut.canonical
        }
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

public enum ThinkingMode: String, Codable, CaseIterable, Hashable, Sendable {
    case auto
    case always
    case never
    public var title: String {
        switch self {
        case .auto: "Авто"
        case .always: "Подумать"
        case .never: "Быстро"
        }
    }
}

public struct ModelSettings: Codable, Equatable, Sendable {
    public var name = "gemma4:e4b"
    public var temperature = 0.4
    public var chatTemperature = 0.7
    public var actionTemperature = 0.1
    public var contextTokens = 16384
    public var idleSeconds = 300
    public var requestTimeoutSeconds = AgentLimits.defaultTimeoutSeconds
    public var toolTimeoutSeconds = AgentLimits.defaultTimeoutSeconds
    public var numPredict = 512
    public var numPredictChat = 512
    public var numPredictAction = 2048
    public var topP: Double? = 0.95
    public var topK: Int? = 64
    public var thinkingMode: ThinkingMode = .auto
    /// Per-request runtime value, not persisted in settings.
    public var think = false
    /// Runtime capability snapshot, not persisted in settings.
    public var capabilities: ModelCapabilities? = nil
    public init() {}
    private enum CodingKeys: String, CodingKey {
        case name, temperature, chatTemperature, actionTemperature, contextTokens, idleSeconds
        case requestTimeoutSeconds, toolTimeoutSeconds, numPredict, numPredictChat, numPredictAction
        case topP = "top_p", topK = "top_k", thinkingMode
    }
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
        let legacy = try values.decodeIfPresent(Int.self, forKey: .numPredict)
        numPredict = legacy ?? 512
        numPredictChat = try values.decodeIfPresent(Int.self, forKey: .numPredictChat) ?? legacy ?? 512
        numPredictAction = try values.decodeIfPresent(Int.self, forKey: .numPredictAction) ?? legacy ?? 2048
        topP = values.contains(.topP) ? try values.decodeIfPresent(Double.self, forKey: .topP) : 0.95
        topK = try values.decodeIfPresent(Int.self, forKey: .topK)
        thinkingMode = try values.decodeIfPresent(ThinkingMode.self, forKey: .thinkingMode) ?? .auto
        think = false
        capabilities = nil
    }
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(name, forKey: .name)
        try values.encode(temperature, forKey: .temperature)
        try values.encode(chatTemperature, forKey: .chatTemperature)
        try values.encode(actionTemperature, forKey: .actionTemperature)
        try values.encode(contextTokens, forKey: .contextTokens)
        try values.encode(idleSeconds, forKey: .idleSeconds)
        try values.encode(requestTimeoutSeconds, forKey: .requestTimeoutSeconds)
        try values.encode(toolTimeoutSeconds, forKey: .toolTimeoutSeconds)
        try values.encode(numPredict, forKey: .numPredict)
        try values.encode(numPredictChat, forKey: .numPredictChat)
        try values.encode(numPredictAction, forKey: .numPredictAction)
        try values.encode(topP, forKey: .topP)
        try values.encodeIfPresent(topK, forKey: .topK)
        try values.encode(thinkingMode, forKey: .thinkingMode)
    }
}

public struct HotkeySettings: Codable, Equatable, Sendable {
    public static let defaultClipboard = "Option+Command+T"
    /// Legacy placeholder from the disabled S7 field; it was never registered.
    static let legacyPlaceholder = "CommandOrControl+Shift+Space"

    public var clipboard = defaultClipboard
    public var enabled = true
    public init() {}

    private enum CodingKeys: String, CodingKey { case clipboard, enabled }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let hadEnabled = values.contains(.enabled)
        let raw = try values.decodeIfPresent(String.self, forKey: .clipboard) ?? Self.defaultClipboard
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        if !hadEnabled && raw == Self.legacyPlaceholder {
            clipboard = Self.defaultClipboard
        } else {
            clipboard = raw
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(clipboard, forKey: .clipboard)
        try values.encode(enabled, forKey: .enabled)
    }
}

public struct PlanningSettings: Codable, Equatable, Sendable {
    public var morningHour = 12
    public var reviewHour = 23
    public var soundEnabled = true
    public init() {}
    private enum CodingKeys: String, CodingKey { case morningHour, reviewHour, soundEnabled }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        morningHour = try values.decodeIfPresent(Int.self, forKey: .morningHour) ?? 12
        reviewHour = try values.decodeIfPresent(Int.self, forKey: .reviewHour) ?? 23
        soundEnabled = try values.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
    }
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(morningHour, forKey: .morningHour)
        try values.encode(reviewHour, forKey: .reviewHour)
        try values.encode(soundEnabled, forKey: .soundEnabled)
    }
}

public struct EnergySettings: Codable, Equatable, Sendable {
    public var enabled = true
    public init() {}
}
