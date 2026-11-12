import Foundation

/// One locally bundled, source-checked ambient fact. The catalog is data only:
/// it grants no tool permissions and is never fetched from the network.
public struct AmbientFact: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let text: String
    public let source: String
    public let sourceURL: String?
    public let checked: String
    public let topic: String

    public init(id: String, text: String, source: String, sourceURL: String? = nil,
                checked: String, topic: String) {
        self.id = id
        self.text = text
        self.source = source
        self.sourceURL = sourceURL
        self.checked = checked
        self.topic = topic
    }

    public var isValid: Bool {
        Self.validID(id)
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && text.count <= 280 && !text.contains("\n")
            && !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && source.count <= 200 && !source.contains("\n")
            && sourceURL.map(Self.validURL) != false
            && Self.validDate(checked)
            && topic.range(of: "^[a-z][a-z-]{1,31}$", options: .regularExpression) != nil
    }

    public static func validID(_ value: String) -> Bool {
        value.range(of: "^[a-z0-9][a-z0-9-]{1,63}$", options: .regularExpression) != nil
    }

    private static func validURL(_ value: String) -> Bool {
        guard value.count <= 500, let url = URL(string: value) else { return false }
        return url.scheme == "https" || url.scheme == "http"
    }

    private static func validDate(_ value: String) -> Bool {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (2000...2100).contains(year), (1...12).contains(month), (1...31).contains(day) else {
            return false
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return false
        }
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return components.year == year && components.month == month && components.day == day
    }
}

public enum AmbientFactError: Error, LocalizedError, Sendable {
    case invalidFact(String)
    case duplicateID(String)
    case tooManyFacts

    public var errorDescription: String? {
        switch self {
        case .invalidFact(let id): "Некорректный факт: \(id)."
        case .duplicateID(let id): "Повторяющийся ID факта: \(id)."
        case .tooManyFacts: "Слишком много фактов в наборе."
        }
    }
}

public struct AmbientFactCatalogFile: Codable, Sendable {
    public let schemaVersion: Int
    public let facts: [AmbientFact]

    public init(schemaVersion: Int = 1, facts: [AmbientFact]) {
        self.schemaVersion = schemaVersion
        self.facts = facts
    }
}

public struct AmbientFactCatalog: Sendable {
    public static let maxFacts = 500
    public let facts: [AmbientFact]

    public init(facts: [AmbientFact]) throws {
        guard facts.count <= Self.maxFacts else { throw AmbientFactError.tooManyFacts }
        var ids = Set<String>()
        for fact in facts {
            guard fact.isValid else { throw AmbientFactError.invalidFact(fact.id) }
            guard ids.insert(fact.id).inserted else { throw AmbientFactError.duplicateID(fact.id) }
        }
        self.facts = facts
    }

    public var count: Int { facts.count }

    public func fact(id: String) -> AmbientFact? {
        facts.first { $0.id == id }
    }

    /// Newest-first recent IDs never participate, so the last 20 facts cannot
    /// repeat. When every remaining fact is recent, the caller stays silent.
    public func select(excluding recent: Set<String>, seed: UInt64) -> AmbientFact? {
        let available = facts.filter { !recent.contains($0.id) }
        guard !available.isEmpty else { return nil }
        return available[Int(seed % UInt64(available.count))]
    }
}
