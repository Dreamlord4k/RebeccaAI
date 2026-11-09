import Foundation

public enum MemoryKind: String, Codable, Sendable { case address, preference, fact }
public enum MemorySource: String, Codable, Sendable { case userRequest, migration }

public enum MemoryScope: Codable, Equatable, Sendable {
    case global
    case topic(String)
}

public struct MemoryRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let kind: MemoryKind
    public let text: String
    public let scope: MemoryScope
    public let source: MemorySource
    public let createdAt: Date
    public let updatedAt: Date
    public let revision: Int
}

extension MemoryRecord {
    static func currentAddress(in records: [MemoryRecord]) -> MemoryRecord? {
        records.filter { $0.kind == .address && $0.scope == .global }.sorted { left, right in
            if left.updatedAt != right.updatedAt { return left.updatedAt > right.updatedAt }
            return left.id.uuidString < right.id.uuidString
        }.first
    }
}

public struct MemorySnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public internal(set) var schemaVersion = currentVersion
    public internal(set) var revision = 0
    public internal(set) var enabled = true
    public internal(set) var migrationComplete = false
    public internal(set) var records: [MemoryRecord] = []
    public init() {}
}

public enum MemoryStoreError: Error, LocalizedError, Equatable {
    case corrupt, unsupportedVersion(Int), invalidRecord, limitExceeded, conflict, notFound, lockFailed
    public var errorDescription: String? {
        switch self {
        case .corrupt: "Файл памяти повреждён; данные не изменены."
        case .unsupportedVersion: "Версия файла памяти не поддерживается; данные не изменены."
        case .invalidRecord: "Проверь текст записи: он должен содержать от 1 до 1000 символов."
        case .limitExceeded: "Достигнут предел памяти; удали ненужные записи."
        case .conflict: "Память изменилась. Загрузи её заново и повтори действие."
        case .notFound: "Запись не найдена. Уточни, что нужно изменить или забыть."
        case .lockFailed: "Не удалось открыть память; проверь доступ к файлу."
        }
    }
}
