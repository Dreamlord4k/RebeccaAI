import Foundation
import RebeccAICore

@MainActor
final class SettingsViewModel: ObservableObject {
    var onApplied: ((Settings) -> Void)?
    @Published var draft = Settings()
    @Published var temperature = "0.4"
    @Published var chatTemperature = "0.7"
    @Published var actionTemperature = "0.1"
    @Published var conversationPersonaEnabled = true
    @Published var browserHistoryEnabled = false
    @Published var contextTokens = "8192"
    @Published var idleSeconds = "300"
    @Published var requestTimeoutSeconds = "120"
    @Published var toolTimeoutSeconds = "120"
    @Published var bundleIDs = ""
    @Published var characterID = ""
    @Published var userNames = ""
    @Published var siteAliases = ""
    @Published var fullscreenAccess = FullscreenAccess.isTrusted
    @Published var errors: [String] = []
    @Published var message = ""
    @Published var busy = true
    @Published var readOnly = false

    private let store: SettingsStore
    private var saved = Settings()

    init(storeFile: URL? = nil) {
        store = SettingsStore(file: storeFile ?? AppStoragePaths.file("settings.json"))
        Task { await load() }
    }

    func load() async {
        busy = true
        defer { busy = false }
        do {
            switch try await store.load() {
            case .ready(let settings):
                saved = settings
                message = ""
                readOnly = false
                reset()
                onApplied?(settings)
            case .invalid(let settings, let fieldErrors):
                saved = settings
                readOnly = false
                reset()
                errors = fieldErrors
                message = "Некоторые поля настроек неверны. Исправьте их и сохраните; исходный файл не изменён."
            case .recovered(let settings, let backup):
                saved = settings
                readOnly = false
                reset()
                onApplied?(settings)
                message = "Не удалось прочитать настройки. Копия сохранена: \(backup.lastPathComponent). Проверьте значения и сохраните их."
            case .unsupportedVersion(let version):
                readOnly = true
                message = "Версия настроек \(version) не поддерживается. Файл сохранён без изменений."
            }
        } catch {
            readOnly = true
            message = "Не удалось открыть настройки: \(error.localizedDescription)"
        }
    }

    func reset() {
        draft = saved
        temperature = String(saved.model.temperature)
        chatTemperature = String(saved.model.chatTemperature)
        actionTemperature = String(saved.model.actionTemperature)
        conversationPersonaEnabled = saved.conversationPersonaEnabled ?? true
        browserHistoryEnabled = saved.browserHistoryEnabled ?? false
        contextTokens = String(saved.model.contextTokens)
        idleSeconds = String(saved.model.idleSeconds)
        requestTimeoutSeconds = String(saved.model.requestTimeoutSeconds)
        toolTimeoutSeconds = String(saved.model.toolTimeoutSeconds)
        bundleIDs = saved.quiet.bundleIds.joined(separator: "\n")
        characterID = saved.characterId ?? ""
        userNames = (saved.userNames ?? []).joined(separator: "\n")
        siteAliases = saved.effectiveSiteAliases.map { "\($0.name) = \($0.url)" }.joined(separator: "\n")
        errors = []
    }

    func saveSiteAlias(name: String, url: String) async throws {
        guard !readOnly && !busy else { throw SettingsStoreError.loadRequired }
        let previousAliases = saved.effectiveSiteAliases.map { "\($0.name) = \($0.url)" }.joined(separator: "\n")
        let aliasesWereUnchanged = siteAliases == previousAliases
        var candidate = saved
        try candidate.setSiteAlias(name: name, url: url)
        try await store.save(candidate)
        saved = candidate
        draft.siteAliases = candidate.siteAliases
        if aliasesWereUnchanged {
            siteAliases = candidate.effectiveSiteAliases.map { "\($0.name) = \($0.url)" }.joined(separator: "\n")
        }
        onApplied?(candidate)
    }

    func save() async {
        guard !readOnly && !busy else { return }
        var candidate = draft
        candidate.conversationPersonaEnabled = conversationPersonaEnabled
        candidate.browserHistoryEnabled = browserHistoryEnabled
        errors = []
        if let value = Double(temperature.replacingOccurrences(of: ",", with: ".")) { candidate.model.temperature = value }
        else { errors.append("model.temperature") }
        if let value = Double(chatTemperature.replacingOccurrences(of: ",", with: ".")) { candidate.model.chatTemperature = value }
        else { errors.append("model.chatTemperature") }
        if let value = Double(actionTemperature.replacingOccurrences(of: ",", with: ".")) { candidate.model.actionTemperature = value }
        else { errors.append("model.actionTemperature") }
        if let value = Int(contextTokens) { candidate.model.contextTokens = value }
        else { errors.append("model.contextTokens") }
        if let value = Int(idleSeconds) { candidate.model.idleSeconds = value }
        else { errors.append("model.idleSeconds") }
        if let value = Int(requestTimeoutSeconds) { candidate.model.requestTimeoutSeconds = value }
        else { errors.append("model.requestTimeoutSeconds") }
        if let value = Int(toolTimeoutSeconds) { candidate.model.toolTimeoutSeconds = value }
        else { errors.append("model.toolTimeoutSeconds") }
        candidate.quiet.bundleIds = bundleIDs.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        candidate.characterId = characterID.isEmpty ? nil : characterID
        candidate.userNames = userNames.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: ",")))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var parsedAliases: [SiteAlias] = []
        for line in siteAliases.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let parts = trimmed.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { errors.append("siteAliases"); continue }
            parsedAliases.append(SiteAlias(name: String(parts[0]).trimmingCharacters(in: .whitespaces),
                                           url: String(parts[1]).trimmingCharacters(in: .whitespaces)))
        }
        candidate.siteAliases = parsedAliases
        candidate = candidate.normalized()
        errors += candidate.validationErrors()
        guard errors.isEmpty else { message = "Исправьте выделенные поля."; return }
        busy = true
        defer { busy = false }
        do {
            try await store.save(candidate)
            saved = candidate
            reset()
            onApplied?(candidate)
            message = "Настройки сохранены."
        } catch SettingsStoreError.changedOnDisk {
            message = "Файл изменился вне приложения. Загрузите настройки заново, чтобы не перезаписать изменения."
            readOnly = true
        } catch {
            message = "Не удалось сохранить настройки: \(error.localizedDescription)"
        }
    }
}
