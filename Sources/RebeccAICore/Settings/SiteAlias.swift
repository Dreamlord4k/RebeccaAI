import Foundation

public struct SiteAlias: Codable, Equatable, Sendable {
    public var name: String
    public var url: String
    public init(name: String, url: String) { self.name = name; self.url = url }
}

public extension Settings {
    var effectiveSiteAliases: [SiteAlias] {
        siteAliases ?? [SiteAlias(name: "ulearn", url: "https://ulearn.me")]
    }

    mutating func setSiteAlias(name: String, url: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 100 else { throw DesktopLinkError.invalidQuery }
        _ = try DesktopLinkAction.validatedURL(url)
        var aliases = effectiveSiteAliases
        aliases.removeAll { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == trimmed.lowercased() }
        aliases.append(SiteAlias(name: trimmed, url: url))
        guard aliases.count <= 100 else { throw DesktopLinkError.invalidQuery }
        siteAliases = aliases
    }

    mutating func removeSiteAlias(name: String) {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        siteAliases = effectiveSiteAliases.filter { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != key }
    }
}
