import Foundation

public struct AmbientFactHistory: Equatable, Sendable {
    public let recentIDs: [String]
    public let shownIDs: [String]

    public init(recentIDs: [String] = [], shownIDs: [String] = []) {
        self.recentIDs = recentIDs
        self.shownIDs = shownIDs
    }

    public static let empty = AmbientFactHistory()
}

/// Durable recent and shown-ID history. Corrupt or missing files are treated as
/// empty; they are never overwritten merely by reading them.
public struct AmbientFactHistoryStore: Sendable {
    public static let schemaVersion = 1
    public static let maxFileBytes = 64 * 1024
    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    public func load() -> AmbientFactHistory {
        guard let data = try? Data(contentsOf: file), data.count <= Self.maxFileBytes,
              let contents = try? JSONDecoder().decode(Contents.self, from: data),
              contents.schemaVersion == Self.schemaVersion else {
            return .empty
        }
        let recent = Self.sanitize(contents.recentIDs, limit: AmbientFactPolicy.recentLimit)
        let shown = Self.sanitize(contents.shownIDs ?? contents.recentIDs,
                                  limit: AmbientFactCatalog.maxFacts)
        return AmbientFactHistory(recentIDs: recent, shownIDs: shown)
    }

    public func save(recentIDs: [String], shownIDs: [String]) throws {
        let recent = Self.sanitize(recentIDs, limit: AmbientFactPolicy.recentLimit)
        let shown = Self.sanitize(shownIDs, limit: AmbientFactCatalog.maxFacts)
        let data = try JSONEncoder().encode(Contents(
            schemaVersion: Self.schemaVersion, recentIDs: recent, shownIDs: shown
        ))
        guard data.count <= Self.maxFileBytes else { throw AmbientFactHistoryError.tooLarge }
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }

    private static func sanitize(_ ids: [String], limit: Int) -> [String] {
        var ordered: [String] = []
        for id in ids where AmbientFact.validID(id) {
            ordered.removeAll { $0 == id }
            ordered.append(id)
        }
        return Array(ordered.suffix(limit))
    }

    private struct Contents: Codable, Sendable {
        let schemaVersion: Int
        let recentIDs: [String]
        let shownIDs: [String]?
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
