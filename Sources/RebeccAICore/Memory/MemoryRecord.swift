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

public struct MemorySnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public internal(set) var schemaVersion = currentVersion
    public internal(set) var revision = 0
    public internal(set) var enabled = true
    public internal(set) var migrationComplete = false
    public internal(set) var records: [MemoryRecord] = []
    public init() {}
}

public enum MemoryStoreError: Error, Equatable {
    case corrupt, unsupportedVersion(Int), invalidRecord, limitExceeded, conflict, notFound, lockFailed
}
