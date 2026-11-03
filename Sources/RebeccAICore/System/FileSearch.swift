import Foundation

public protocol FileSearchPort: Sendable {
    func findFiles(query: String, limit: Int) async throws -> FileSearchResult
}

public struct FileSearchResult: Sendable, Equatable {
    public let paths: [String]
    public let truncated: Bool
    public init(paths: [String], truncated: Bool) { self.paths = paths; self.truncated = truncated }
}

public enum FileSearchError: Error, LocalizedError {
    case invalidQuery, unavailable
    public var errorDescription: String? {
        switch self {
        case .invalidQuery: "Некорректный поисковый запрос."
        case .unavailable: "Поиск файлов недоступен."
        }
    }
}

public enum SpotlightQuery {
    public static func expression(_ query: String) throws -> String {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !query.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw FileSearchError.invalidQuery
        }
        var escaped = ""
        for character in query {
            if "\\\"*?".contains(character) { escaped.append("\\") }
            escaped.append(character)
        }
        return "kMDItemFSName == \"*\(escaped)*\"cd"
    }

    public static func matches(path: String, query: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
