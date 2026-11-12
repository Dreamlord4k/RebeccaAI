import Foundation
import RebeccAICore

struct AliasEntry: Identifiable, Equatable {
    let id: UUID
    var name: String
    var url: String
    init(id: UUID = UUID(), name: String = "", url: String = "") {
        self.id = id; self.name = name; self.url = url
    }
}

@MainActor
final class SettingsViewModel: ObservableObject {
    var onApplied: ((Settings) -> Void)?
    /// Set by the app layer; returns a user-facing reason when Carbon cannot
    /// register the combination. Validation must not change the active hotkey.
    var validateHotkey: ((HotkeySettings) -> String?)?
    var onFinishedLoading: (() -> Void)?
    var retentionPreviewHandler: ((RetentionPeriod) async -> RetentionCleanupPreview?)?
    var retentionCleanupHandler: ((RetentionPeriod) async -> RetentionCleanupResult?)?
    @Published var draft = Settings()
    @Published var aliasEntries: [AliasEntry] = []
    @Published var chatTemperature = "0.7"
    @Published var actionTemperature = "0.1"
    @Published var conversationPersonaEnabled = true
    @Published var browserHistoryEnabled = false
    @Published var historyRetention: RetentionPeriod = .forever
    @Published var retentionPreview: RetentionCleanupPreview?
    @Published var retentionConfirmation = false
    @Published var retentionMessage = ""
    @Published var contextTokens = "16384"
    @Published var idleSeconds = "300"
    @Published var requestTimeoutSeconds = "120"
    @Published var toolTimeoutSeconds = "120"
    @Published var numPredictChat = "512"
    @Published var numPredictAction = "2048"
    @Published var topP = "0.95"
    @Published var topK = ""
    @Published var thinkingMode: ThinkingMode = .auto
    @Published var bundleIDs = ""
    @Published var characterID = ""
    @Published var userNames = ""
    @Published var addressMigrationPending = true
    @Published var fullscreenAccess = FullscreenAccess.isTrusted
    @Published var hotkeyStatus = "Не зарегистрирована."
    @Published var errors: [String] = []
    @Published var modelMessage = ""
    @Published var journalMessage = ""
    @Published var message = ""
    @Published var busy = true
    @Published var readOnly = false

    private let store: SettingsStore
    private let memory: MemoryService
    private var saved = Settings()
    private var started = false
    private var didNotifyFinishedLoading = false
    private let autoLoad: Bool

    init(storeFile: URL? = nil, autoLoad: Bool = true) {
        let settingsFile = storeFile ?? AppStoragePaths.file("settings.json")
        store = SettingsStore(file: settingsFile)
        memory = MemoryService(store: MemoryStore(file: settingsFile.deletingLastPathComponent().appendingPathComponent("memory.json")))
        self.autoLoad = autoLoad
        if autoLoad { start() }
    }

    func start() {
        guard !started else { return }
        started = true
        Task { await load() }
    }

    func addAlias() { aliasEntries.append(AliasEntry()) }
    func removeAlias(_ id: UUID) { aliasEntries.removeAll { $0.id == id } }

    func load() async {
        busy = true
        defer {
            busy = false
            if !didNotifyFinishedLoading {
                didNotifyFinishedLoading = true
                onFinishedLoading?()
            }
        }
        do {
            switch try await store.load() {
            case .ready(let settings):
                var base = settings
                if base.contextDefaultMigratedTo16k != true {
                    if base.model.contextTokens == 8192 {
                        base.model.contextTokens = 16384
                    }
                    base.contextDefaultMigratedTo16k = true
                    do { try await store.save(base) }
                    catch { message = "Не удалось сохранить маркер контекста 16k: \(error.localizedDescription)" }
                }
                var migrated = base
                addressMigrationPending = true
                do {
                    try await memory.migrateAddresses(base.userNames ?? [])
                    if settings.userNames != nil {
                        migrated.userNames = nil
                        try await store.save(migrated)
                    }
                    addressMigrationPending = false
                    message = ""
                } catch {
                    migrated = base
                    message = "Не удалось перенести обращения в память. Старые настройки сохранены: \(error.localizedDescription)"
                }
                saved = migrated
                readOnly = addressMigrationPending
                reset()
                onApplied?(migrated)
            case .invalid(let settings, let fieldErrors):
                addressMigrationPending = try await !memory.list().migrationComplete
                saved = settings
                readOnly = false
                reset()
                errors = fieldErrors
                message = "Некоторые поля настроек неверны. Исправьте их и сохраните; исходный файл не изменён."
            case .recovered(let settings, let backup):
                addressMigrationPending = try await !memory.list().migrationComplete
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
        chatTemperature = String(saved.model.chatTemperature)
        actionTemperature = String(saved.model.actionTemperature)
        conversationPersonaEnabled = saved.conversationPersonaEnabled ?? true
        browserHistoryEnabled = saved.browserHistoryEnabled ?? false
        historyRetention = saved.historyRetention ?? .forever
        retentionPreview = nil
        retentionConfirmation = false
        retentionMessage = ""
        contextTokens = String(saved.model.contextTokens)
        idleSeconds = String(saved.model.idleSeconds)
        requestTimeoutSeconds = String(saved.model.requestTimeoutSeconds)
        toolTimeoutSeconds = String(saved.model.toolTimeoutSeconds)
        numPredictChat = String(saved.model.numPredictChat)
        numPredictAction = String(saved.model.numPredictAction)
        topP = saved.model.topP.map { String($0) } ?? ""
        topK = saved.model.topK.map(String.init) ?? ""
        thinkingMode = saved.model.thinkingMode
        bundleIDs = saved.quiet.bundleIds.joined(separator: "\n")
        characterID = saved.characterId ?? ""
        userNames = (saved.userNames ?? []).joined(separator: "\n")
        aliasEntries = saved.effectiveSiteAliases.map { AliasEntry(name: $0.name, url: $0.url) }
        errors = []
    }

    func requestRetentionCleanup() async {
        retentionMessage = ""
        guard historyRetention != .forever else {
            retentionMessage = "При «Всегда» автоочистка не выполняется."
            return
        }
        guard let handler = retentionPreviewHandler else {
            retentionMessage = "Хранилище чатов недоступно."
            return
        }
        guard let preview = await handler(historyRetention) else {
            retentionMessage = "Не удалось проверить старые чаты."
            return
        }
        retentionPreview = preview
        guard preview.count > 0 else {
            retentionMessage = "Нет чатов старше выбранного срока."
            return
        }
        retentionConfirmation = true
    }

    func confirmRetentionCleanup() async {
        retentionConfirmation = false
        guard let handler = retentionCleanupHandler else {
            retentionMessage = "Хранилище чатов недоступно."
            return
        }
        let policy = historyRetention
        guard let result = await handler(policy) else {
            retentionMessage = "Не удалось очистить старые чаты."
            return
        }
        var text = "Удалено чатов: \(result.deletedCount). Освобождено: \(Self.byteText(result.freedBytes))."
        if !result.failedSessionIDs.isEmpty {
            text += " Не удалось удалить: \(result.failedSessionIDs.count)."
        }
        retentionMessage = text
        retentionPreview = nil
    }

    static func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    func saveSiteAlias(name: String, url: String) async throws {
        guard !readOnly && !busy else { throw SettingsStoreError.loadRequired }
        let previousAliases = saved.effectiveSiteAliases.map { AliasEntry(name: $0.name, url: $0.url) }
        let aliasesWereUnchanged = aliasEntries == previousAliases
        var candidate = saved
        try candidate.setSiteAlias(name: name, url: url)
        try await store.save(candidate)
        saved = candidate
        draft.siteAliases = candidate.siteAliases
        if aliasesWereUnchanged {
            aliasEntries = candidate.effectiveSiteAliases.map { AliasEntry(name: $0.name, url: $0.url) }
        }
        onApplied?(candidate)
    }

    func save() async {
        guard !readOnly && !busy else { return }
        var candidate = draft
        candidate.conversationPersonaEnabled = conversationPersonaEnabled
        candidate.browserHistoryEnabled = browserHistoryEnabled
        candidate.historyRetention = historyRetention == .forever ? nil : historyRetention
        candidate.contextDefaultMigratedTo16k = true
        errors = []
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
        if let value = Int(numPredictChat) { candidate.model.numPredictChat = value }
        else { errors.append("model.numPredictChat") }
        if let value = Int(numPredictAction) { candidate.model.numPredictAction = value }
        else { errors.append("model.numPredictAction") }
        if topP.trimmingCharacters(in: .whitespaces).isEmpty { candidate.model.topP = nil }
        else if let value = Double(topP.replacingOccurrences(of: ",", with: ".")) { candidate.model.topP = value }
        else { errors.append("model.topP") }
        if topK.trimmingCharacters(in: .whitespaces).isEmpty { candidate.model.topK = nil }
        else if let value = Int(topK) { candidate.model.topK = value }
        else { errors.append("model.topK") }
        candidate.model.thinkingMode = thinkingMode
        candidate.quiet.bundleIds = bundleIDs.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        candidate.characterId = characterID.isEmpty ? nil : characterID
        if addressMigrationPending {
            candidate.userNames = userNames.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: ",")))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        } else { candidate.userNames = nil }
        var parsedAliases: [SiteAlias] = []
        for entry in aliasEntries {
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = entry.url.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty && url.isEmpty { continue }
            guard !name.isEmpty, !url.isEmpty else { errors.append("siteAliases"); continue }
            parsedAliases.append(SiteAlias(name: name, url: url))
        }
        candidate.siteAliases = parsedAliases
        if !candidate.obsidian.vaultPath.isEmpty,
           (try? FileTarget.resolve(candidate.obsidian.vaultPath, allowDirectory: true))?.isDirectory != true {
            errors.append("obsidian.vaultPath")
        }
        candidate = candidate.normalized()
        errors += candidate.validationErrors()
        var hotkeyValidationMessage: String?
        if errors.isEmpty, let reason = validateHotkey?(candidate.hotkeys) {
            errors.append("hotkeys.clipboard")
            hotkeyValidationMessage = reason
        }
        guard errors.isEmpty else {
            message = hotkeyValidationMessage ?? "Исправьте выделенные поля."
            return
        }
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
