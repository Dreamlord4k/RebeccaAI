import Foundation

/// An effect describes the boundary it needs, independently of routing hints.
public enum ToolAuthorityRule: Sendable, Equatable {
    case explicitApproval, fileWrite, legacyFileWrite, directoryWrite
    case openFile, reveal, openSite, openURL, openApplication, openApplicationNamed
    case selectedApplication, obsidianOpen, youtubeSearch, dailyNote, memory, shell
}

/// Only the current user message and an explicit mode selection enter this value.
/// Tool output, attachments, memory, and assistant turns are never consulted.
public struct UserToolAuthority: Sendable {
    public let text: String
    public let intent: RequestIntent
    public init(text: String, selection: RequestIntent? = nil) {
        self.text = text
        self.intent = selection ?? (MemoryIntent.parse(text) == nil ? RequestIntent.classify(text) : .action)
    }
}

enum ToolAuthorityDecision: Equatable { case allow, confirm, deny }

enum ToolAuthorization {
    static func decide(definition: ToolDefinition, arguments: ToolArguments,
                       source: ToolSource, context: ToolContext) -> ToolAuthorityDecision {
        guard source == .llm, definition.risk != .read else { return .allow }
        guard let authority = context.userAuthority, authority.intent == .action,
              !CommandVerb.isHowTo(authority.text), !CommandVerb.startsNegatedAction(authority.text) else { return .deny }
        let text = authority.text
        func argument(_ key: String) -> String? {
            guard case let .string(value)? = arguments.values[key], !value.isEmpty else { return nil }
            return value
        }
        switch definition.authorityRule {
        case .explicitApproval:
            return .confirm
        case .fileWrite, .legacyFileWrite, .directoryWrite:
            guard let path = argument("path") else { return .deny }
            if definition.authorityRule == .legacyFileWrite && arguments.values["overwrite"] == .boolean(true) {
                guard case .string? = arguments.values["version"] else { return .deny }
            }
            var daily: [String] = []
            if isDailyWrite(text), let settings = context.obsidian,
               let relative = try? DailyTarget.relativePath(settings: settings),
               let path = try? DailyTarget.absolutePath(relative: relative, settings: settings) { daily = [path] }
            let scope = WriteScope.from(userText: maskQuotes(text), additionalFilePaths: daily)
            let allowed = definition.authorityRule == .directoryWrite ? scope.permitsDirectory(path) : scope.permitsFile(path)
            return allowed ? .allow : .deny
        case .openFile, .reveal:
            guard let target = argument("path") else { return .deny }
            return matchingAction(text, target: target, presentation: definition.authorityRule == .reveal) ? .allow : .deny
        case .openSite:
            guard let target = argument("name") else { return .deny }
            return matchingAction(text, target: target) ? .allow : .deny
        case .openURL:
            guard let target = argument("url"), (try? DesktopLinkAction.validatedURL(target)) != nil else { return .deny }
            return matchingAction(text, target: target) ? .allow : .deny
        case .openApplication:
            guard let target = argument("bundleId") else { return .deny }
            return matchingAction(text, target: target) ? .allow : .deny
        case .openApplicationNamed:
            guard let target = argument("name") else { return .deny }
            return matchingAction(text, target: target, activation: true) ? .allow : .deny
        case .selectedApplication:
            return .deny // Only an actual user selection can call this tool.
        case .obsidianOpen:
            guard let target = argument("file") else { return .deny }
            if matchingAction(text, target: target) { return .allow }
            if target.hasSuffix(".md"), matchingAction(text, target: String(target.dropLast(3))) { return .allow }
            if let settings = context.obsidian, let daily = try? DailyTarget.relativePath(settings: settings),
               target == daily, isDailyRequest(text), dailyOpening(text) { return .allow }
            return .deny
        case .youtubeSearch:
            guard let query = argument("query"), containsYouTube(maskQuotes(text)),
                  matchingAction(text, target: query, presentation: true, includeSearch: true) else { return .deny }
            return .allow
        case .dailyNote:
            guard isDailyWrite(text) else { return .deny }
            if arguments.values["open"] == .boolean(true) && !dailyOpening(text) { return .deny }
            return .allow
        case .memory:
            guard let intent = context.memoryIntent, MemoryIntent.parse(text) == intent else { return .deny }
            return .allow
        case .shell:
            guard let command = argument("command") else { return .deny }
            return actionSegments(text).contains { segment in
                CommandVerb.executionSubject(maskQuotes(segment)) != nil &&
                    CommandVerb.explicitShellCommand(segment) == command
            } ? .allow : .deny
        }
    }

    private static func isDailyRequest(_ text: String) -> Bool {
        let value = maskQuotes(text)
        guard DailyTarget.isDailyRequest(value) else { return false }
        let word = #"(?<![\p{L}\p{N}_])(?:daily(?![\p{L}\p{N}_./-])|дневник[\p{L}]*|ежедневник[\p{L}]*)(?![\p{L}\p{N}_])"#
        if value.range(of: word, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let time = #"(?i)(?<![\p{L}\p{N}_])(?:сегодня[\p{L}]*|ежедневн[\p{L}]*)(?![\p{L}\p{N}_])"#
        let note = #"(?i)(?<![\p{L}\p{N}_])заметк[\p{L}]*(?![\p{L}\p{N}_])"#
        return value.range(of: time, options: .regularExpression) != nil && value.range(of: note, options: .regularExpression) != nil
    }
    private static func isDailyWrite(_ text: String) -> Bool {
        isDailyRequest(text) && actionSegments(text).contains { segment in
            CommandVerb.containsWriting(maskQuotes(segment)) && isDailyRequest(segment)
        }
    }
    private static func containsYouTube(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("youtube") || lower.contains("ютуб")
    }
    private static func dailyOpening(_ text: String) -> Bool {
        actionSegments(text).contains { segment in
            let visible = maskQuotes(segment)
            guard CommandVerb.containsOpening(visible) else { return false }
            if isDailyRequest(visible) { return true }
            guard let range = CommandVerb.openingRanges(in: visible).first else { return false }
            let tail = (visible as NSString).substring(from: range.upperBound)
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
            return tail.isEmpty || ["её", "ее"].contains(tail)
        }
    }
    private static func matchingAction(_ text: String, target: String, presentation: Bool = false,
                                       includeSearch: Bool = false, activation: Bool = false) -> Bool {
        let expanded = target.hasPrefix(NSHomeDirectory() + "/") ? "~" + target.dropFirst(NSHomeDirectory().count) : target
        return actionSegments(text).contains { segment in
            let visible = maskQuotes(segment)
            let hasVerb = CommandVerb.containsOpening(visible) || (presentation && CommandVerb.containsPresentation(visible)) ||
                (includeSearch && CommandVerb.startsAction(visible)) ||
                (activation && CommandVerb.startsAction(visible) && visible.lowercased().contains("актив"))
            return hasVerb && (containsAuthorizedTarget(target, in: segment) || containsAuthorizedTarget(String(expanded), in: segment))
        }
    }
    private static func containsAuthorizedTarget(_ target: String, in text: String) -> Bool {
        guard !target.isEmpty else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: target)
        let before = #"(?<![\p{L}\p{N}_./~?&%#=+@:-])"#
        let after = #"(?![\p{L}\p{N}_/~?&%#=+@:-]|\.(?=[\p{L}\p{N}]))"#
        guard let match = text.range(of: before + escaped + after, options: [.regularExpression, .caseInsensitive]) else { return false }
        let offset = NSRange(match, in: text).location
        let prefix = (maskQuotes(text) as NSString).substring(to: offset)
        return prefix.range(of: #"(?i)(?<![\p{L}\p{N}_])не(?=\s)"#, options: .regularExpression) == nil
    }
    /// Split at action boundaries and punctuation, so a negated second action
    /// cannot grant authority to a different target in the same message.
    private static func actionSegments(_ text: String) -> [String] {
        let masked = maskQuotes(text)
        let ranges = CommandVerb.actionRanges(in: masked)
        let original = text as NSString, visible = masked as NSString
        var result: [String] = []
        for (index, range) in ranges.enumerated() {
            let prefix = visible.substring(to: range.location)
            if prefix.range(of: #"(?i)(?:^|\s)не(?:\s+надо|\s+нужно|\s+стоит)?\s*$"#,
                            options: .regularExpression) != nil { continue }
            var end = index + 1 < ranges.count ? ranges[index + 1].location : visible.length
            let span = NSRange(location: range.upperBound, length: max(0, end - range.upperBound))
            let separator = visible.rangeOfCharacter(from: CharacterSet(charactersIn: ",;\n"), options: [], range: span)
            if separator.location != NSNotFound { end = separator.location }
            guard end >= range.location else { continue }
            result.append(original.substring(with: NSRange(location: range.location, length: end - range.location)))
        }
        return result
    }
    /// Keep offsets stable while excluding quoted instructions from verb detection.
    private static func maskQuotes(_ text: String) -> String {
        var closing: Character?
        var result = ""
        var lineStart = true
        var blockQuote = false
        for character in text {
            if character == "\n" { result.append(character); lineStart = true; blockQuote = false; continue }
            if lineStart && (character == " " || character == "\t") { result.append(character); continue }
            if lineStart { blockQuote = character == ">"; lineStart = false }
            if blockQuote { result.append(String(repeating: " ", count: String(character).utf16.count)); continue }
            if let expected = closing {
                result.append(String(repeating: " ", count: String(character).utf16.count))
                if character == expected { closing = nil }
            } else if character == "«" || character == "“" || character == "‘" || character == "\"" || character == "'" || character == "`" {
                closing = character == "«" ? "»" : (character == "“" ? "”" : (character == "‘" ? "’" : character))
                result.append(" ")
            } else { result.append(character) }
        }
        return result
    }
}
