import Foundation

public enum WebsiteResolution: Equatable, Sendable {
    case resolved(URL)
    case needsClarification
}

public enum WebsiteResolver {
    public static func clarification(name: String, history: (any BrowserHistoryPort)?) async -> WebsiteChoiceRequired {
        guard let history, !name.isEmpty else { return WebsiteChoiceRequired(name: name) }
        let result = await history.findWebsites(named: name)
        var seen = Set<String>()
        let safe = result.candidates.filter { candidate in
            guard candidate.kind == .website, candidate.source == .browserHistory,
                  let url = try? DesktopLinkAction.validatedURL(candidate.address),
                  let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  parts.query == nil, parts.fragment == nil, seen.insert(candidate.address).inserted else { return false }
            return true
        }
        return WebsiteChoiceRequired(name: name, candidates: Array(safe.prefix(5)), historyUnavailable: result.unavailable)
    }
    public static func explicitName(_ input: String, nouns: [String]) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for noun in nouns where !noun.isEmpty {
            let pattern = #"^(?:(?:мой|моя|моё|мое|наш|наша|наше)\s+)?"# + NSRegularExpression.escapedPattern(for: noun) + #"(?:\s+|$)"#
            if let range = value.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                let subject = String(value[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                return subject.isEmpty ? value : subject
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
