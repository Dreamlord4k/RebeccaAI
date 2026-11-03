import Foundation

public enum SettingsLoadResult: Equatable, Sendable {
    case ready(Settings)
    case invalid(Settings, errors: [String])
    case recovered(Settings, backup: URL)
    case unsupportedVersion(Int)
}

public enum SettingsStoreError: Error, LocalizedError, Equatable {
    case loadRequired
    case unsupportedVersion(Int)
    case invalidSettings([String])
    case changedOnDisk
    public var errorDescription: String? {
        switch self {
        case .loadRequired: "Сначала загрузите настройки."
        case .unsupportedVersion(let version): "Версия настроек \(version) не поддерживается; файл не изменён."
        case .invalidSettings(let fields): "Проверьте поля настроек: \(fields.joined(separator: ", "))."
        case .changedOnDisk: "Файл настроек изменился вне приложения. Загрузите его заново."
        }
    }
}

public actor SettingsStore {
    private let file: URL
    private var loaded = false
    private var lockedVersion: Int?
    private var lastRead: Data?

    public init(file: URL) { self.file = file }

    public func load() throws -> SettingsLoadResult {
        loaded = false
        lockedVersion = nil
        lastRead = nil
        guard FileManager.default.fileExists(atPath: file.path) else {
            loaded = true
            return .ready(Settings())
        }
        let data = try Data(contentsOf: file)
        if let version = try? JSONDecoder().decode(VersionProbe.self, from: data).schemaVersion,
           version != Settings.currentVersion {
            loaded = true
            lockedVersion = version
            lastRead = data
            return .unsupportedVersion(version)
        }
        do {
            let settings = try JSONDecoder().decode(Settings.self, from: data)
            let errors = settings.validationErrors()
            loaded = true
            lastRead = data
            guard errors.isEmpty else { return .invalid(settings, errors: errors) }
            return .ready(settings.normalized())
        } catch {
            let backup = file.deletingLastPathComponent().appendingPathComponent(
                "\(file.lastPathComponent).corrupt-\(UUID().uuidString)"
            )
            try FileManager.default.copyItem(at: file, to: backup)
            loaded = true
            lastRead = data
            return .recovered(Settings(), backup: backup)
        }
    }

    public func save(_ settings: Settings) throws {
        guard loaded else { throw SettingsStoreError.loadRequired }
        if let lockedVersion { throw SettingsStoreError.unsupportedVersion(lockedVersion) }
        let normalized = settings.normalized()
        let errors = normalized.validationErrors()
        guard errors.isEmpty else { throw SettingsStoreError.invalidSettings(errors) }
        let current: Data?
        if FileManager.default.fileExists(atPath: file.path) {
            current = try Data(contentsOf: file)
        } else {
            current = nil
        }
        guard current == lastRead else { throw SettingsStoreError.changedOnDisk }
        let data = try JSONEncoder().encode(normalized)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        lastRead = data
    }
}

private struct VersionProbe: Decodable {
    let schemaVersion: Int
}
