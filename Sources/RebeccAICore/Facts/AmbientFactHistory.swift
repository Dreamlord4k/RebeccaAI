import Foundation

/// Durable recent-ID history. Corrupt or missing files are treated as empty;
/// they are never overwritten merely by reading them.
public struct AmbientFactHistoryStore: Sendable {
    public static let schemaVersion = 1
    public static let maxFileBytes = 16 * 1024
    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    public func load() -> [String] {
        guard let data = try? Data(contentsOf: file), data.count <= Self.maxFileBytes,
              let contents = try? JSONDecoder().decode(Contents.self, from: data),
              contents.schemaVersion == Self.schemaVersion else {
            return []
        }
        return Self.sanitize(contents.recentIDs)
    }

    public func save(_ ids: [String]) throws {
        let cleaned = Self.sanitize(ids)
        let data = try JSONEncoder().encode(Contents(schemaVersion: Self.schemaVersion, recentIDs: cleaned))
        guard data.count <= Self.maxFileBytes else { throw AmbientFactHistoryError.tooLarge }
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }

    private static func sanitize(_ ids: [String]) -> [String] {
        var ordered: [String] = []
        for id in ids where AmbientFact.validID(id) {
            ordered.removeAll { $0 == id }
            ordered.append(id)
        }
        return Array(ordered.suffix(AmbientFactPolicy.recentLimit))
    }

    private struct Contents: Codable, Sendable {
        let schemaVersion: Int
        let recentIDs: [String]
    }
}

public enum AmbientFactHistoryError: Error, LocalizedError, Sendable {
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .tooLarge: "История фактов превышает допустимый размер."
        }
    }
}
