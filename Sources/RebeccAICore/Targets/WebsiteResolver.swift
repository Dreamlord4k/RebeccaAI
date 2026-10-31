import Foundation

public enum WebsiteResolution: Equatable, Sendable {
    case resolved(URL)
    case needsClarification
}

public enum WebsiteResolver {
    public static func explicitName(_ input: String, nouns: [String]) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for noun in nouns where !noun.isEmpty {
            let pattern = "^" + NSRegularExpression.escapedPattern(for: noun) + #"(?:\s+|$)"#
            if let range = value.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                return String(value[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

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
