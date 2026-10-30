import Foundation

public enum WebsiteResolution: Equatable, Sendable {
    case resolved(URL)
    case needsClarification
}

public enum WebsiteResolver {
    public static func resolve(_ input: String, aliases: [SiteAlias]) -> WebsiteResolution {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return .needsClarification }
        if let url = try? DesktopLinkAction.validatedURL(value) {
            return .resolved(url)
        }
        let matches = aliases.filter {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(value) == .orderedSame
        }
        guard matches.count == 1, let url = try? DesktopLinkAction.validatedURL(matches[0].url) else {
            return .needsClarification
        }
        return .resolved(url)
    }
}
