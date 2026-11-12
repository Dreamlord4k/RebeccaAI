import Foundation

/// An effect describes the boundary it needs, independently of routing hints.
public enum ToolAuthorityRule: Sendable, Equatable {
    case explicitApproval, fileWrite, legacyFileWrite, directoryWrite
    case openFile, reveal, openSite, openURL, openApplication, openApplicationNamed
    case selectedApplication, obsidianOpen, youtubeSearch, dailyNote, memory, shell, reminder, task
}

/// Only the current user message, an explicit mode selection and a typed
/// continuation enter this value. Tool output, attachments, memory and
/// assistant turns are never consulted.
public struct UserToolAuthority: Sendable {
    public let text: String
    public let intent: RequestIntent
    public let request: UserRequestContext
    public let sourceText: String
    public let inheritedEffects: Set<ToolAuthorityRule>
    public let filePaths: Set<String>
    public let directoryPaths: Set<String>
    public let urls: Set<String>
    public let referencedFile: String?
    public let referencedURL: String?
    public let clarifiedPath: String?
    public let clarifiedIsDirectory: Bool?

    public init(text: String, selection: RequestIntent? = nil) {
        self.text = text
        let explicitReminder = !ReminderIntent.parse(text).isEmpty || ReminderIntent.hasAnyActionVerb(text)
        self.intent = selection ?? ((MemoryIntent.parse(text) != nil || explicitReminder)
            ? .action : RequestIntent.classify(text))
        self.request = UserRequestContext(text: text)
        self.sourceText = text
        self.inheritedEffects = []
        self.filePaths = request.filePaths
        self.directoryPaths = request.directoryPaths
        self.urls = request.urls
        self.referencedFile = nil
        self.referencedURL = nil
        self.clarifiedPath = nil
        self.clarifiedIsDirectory = nil
    }

    init(text: String, selection: RequestIntent?, referencedFile: String) {
        self.text = text
        self.intent = selection ?? .action
        self.request = UserRequestContext(text: text)
        self.sourceText = text
        self.inheritedEffects = []
        self.filePaths = request.filePaths.union([referencedFile])
        self.directoryPaths = request.directoryPaths
        self.urls = request.urls
        self.referencedFile = referencedFile
        self.referencedURL = nil
        self.clarifiedPath = nil
        self.clarifiedIsDirectory = nil
    }

    init(text: String, referencedURL: String) {
        self.text = text
        self.intent = .action
        self.request = UserRequestContext(text: text)
        self.sourceText = text
        self.inheritedEffects = []
        self.filePaths = request.filePaths
        self.directoryPaths = request.directoryPaths
        self.urls = request.urls.union([referencedURL])
        self.referencedFile = nil
        self.referencedURL = referencedURL
        self.clarifiedPath = nil
        self.clarifiedIsDirectory = nil
    }

    init(text: String, task: ToolTaskState, reply: UserRequestContext? = nil) {
        let original = UserRequestContext(text: task.originalText)
        self.text = text
        self.intent = .action
        self.request = original
        self.sourceText = task.originalText
        self.inheritedEffects = task.effects.union(original.effects)
        self.filePaths = task.filePaths.union(original.filePaths).union(reply?.filePaths ?? [])
        self.directoryPaths = task.directoryPaths.union(original.directoryPaths).union(reply?.directoryPaths ?? [])
        self.urls = task.urls.union(original.urls).union(reply?.urls ?? [])
        self.referencedFile = nil
        self.referencedURL = nil
        self.clarifiedPath = reply?.filePaths.first ?? reply?.directoryPaths.first
        self.clarifiedIsDirectory = reply?.directoryPaths.isEmpty == false
    }

    init(text: String, task: ToolTaskState, clarifiedPath: String, isDirectory: Bool) {
        let original = UserRequestContext(text: task.originalText)
        self.text = text
        self.intent = .action
        self.request = original
        self.sourceText = task.originalText
        self.inheritedEffects = task.effects.union(original.effects)
        self.filePaths = task.filePaths.union(original.filePaths).union(isDirectory ? [] : [clarifiedPath])
        self.directoryPaths = task.directoryPaths.union(original.directoryPaths).union(isDirectory ? [clarifiedPath] : [])
        self.urls = task.urls.union(original.urls)
        self.referencedFile = nil
        self.referencedURL = nil
        self.clarifiedPath = clarifiedPath
        self.clarifiedIsDirectory = isDirectory
    }

    public func allows(_ rule: ToolAuthorityRule) -> Bool {
        request.allows(rule) || inheritedEffects.contains(rule)
    }

    /// Current text plus the original request for a typed continuation.
    var fullText: String {
        sourceText == text ? text : sourceText + "\n" + text
    }
}

enum ToolAuthorityDecision: Equatable { case allow, confirm, deny }

enum ToolAuthorization {
    static func decide(definition: ToolDefinition, arguments: ToolArguments,
                       source: ToolSource, context: ToolContext) -> ToolAuthorityDecision {
        guard source == .llm, definition.risk != .read else { return .allow }
        guard let authority = context.userAuthority,
              authority.intent != .conversation, authority.intent != .question,
              !CommandVerb.isHowTo(authority.text), !CommandVerb.startsNegatedAction(authority.text) else { return .deny }
        let text = authority.fullText
        func argument(_ key: String) -> String? {
            guard case let .string(value)? = arguments.values[key], !value.isEmpty else { return nil }
            return value
        }
        switch definition.authorityRule {
        case .explicitApproval:
            return .confirm
        case .fileWrite, .legacyFileWrite, .directoryWrite:
            guard let path = argument("path") else { return .deny }
            let required: ToolAuthorityRule = definition.authorityRule == .directoryWrite ? .directoryWrite : .fileWrite
            guard authority.allows(required) else { return fallback(authority, target: path, rule: required) }
            if definition.authorityRule == .legacyFileWrite && arguments.values["overwrite"] == .boolean(true) {
                guard case .string? = arguments.values["version"] else { return .deny }
            }
            var daily: [String] = []
            if authority.allows(.dailyNote), let settings = context.obsidian,
               let relative = try? DailyTarget.relativePath(settings: settings),
               let target = try? DailyTarget.absolutePath(relative: relative, settings: settings) { daily = [target] }
            let base = WriteScope.from(userText: maskQuotes(authority.fullText), additionalFilePaths: daily)
            let scope = WriteScope(filePaths: base.filePaths.union(definition.authorityRule == .directoryWrite ? [] : authority.filePaths),
                                   directoryPaths: base.directoryPaths.union(definition.authorityRule == .directoryWrite ? authority.directoryPaths : []),
                                   directoryFileRoots: base.directoryFileRoots)
            let allowed = definition.authorityRule == .directoryWrite ? scope.permitsDirectory(path) : scope.permitsFile(path)
            return allowed ? .allow : .deny
        case .openFile, .reveal:
            guard let target = argument("path") else { return .deny }
            let rule: ToolAuthorityRule = definition.authorityRule == .reveal ? .reveal : .openFile
            guard authority.allows(rule) else { return fallback(authority, target: target, rule: rule) }
            if rule == .openFile && authority.referencedFile == target { return .allow }
            if rule == .openFile && authority.clarifiedPath == target { return .allow }
            // A path mentioned in an earlier write clause is not an opening
            // target. The ambiguous-intent fallback must not approve it.
            return matchingAction(text, target: target, presentation: true) ? .allow : .deny
        case .openSite:
            guard let target = argument("name") else { return .deny }
            guard authority.allows(.openSite) else { return fallback(authority, target: target, rule: .openSite) }
            if matchingAction(text, target: target) { return .allow }
            if authority.request.desiredState, containsAuthorizedTarget(target, in: text) { return .allow }
            return fallback(authority, target: target, rule: .openSite)
        case .openURL:
            guard let target = argument("url"), (try? DesktopLinkAction.validatedURL(target)) != nil else { return .deny }
            guard authority.allows(.openURL) else { return fallback(authority, target: target, rule: .openURL) }
            if authority.referencedURL == target { return .allow }
            if let canonical = canonicalURL(target), authority.urls.contains(where: { canonicalURL($0) == canonical }) { return .allow }
            if matchingAction(text, target: target) { return .allow }
            return fallback(authority, target: target, rule: .openURL)
        case .openApplication:
            guard let target = argument("bundleId") else { return .deny }
            guard authority.allows(.openApplication) else { return fallback(authority, target: target, rule: .openApplication) }
            return matchingAction(text, target: target) ? .allow : fallback(authority, target: target, rule: .openApplication)
        case .openApplicationNamed:
            guard let target = argument("name") else { return .deny }
            guard authority.allows(.openApplicationNamed) else { return fallback(authority, target: target, rule: .openApplicationNamed) }
            if matchingAction(text, target: target, activation: true) { return .allow }
            // "Найди приложение Editor и запусти его" names the target in a
            // previous clause; the opening verb refers back to it.
            if CommandVerb.containsOpening(text), containsAuthorizedTarget(target, in: text) { return .allow }
            return fallback(authority, target: target, rule: .openApplicationNamed)
        case .selectedApplication:
            return .deny // Only an actual user selection can call this tool.
        case .obsidianOpen:
            guard let target = argument("file") else { return .deny }
            guard authority.allows(.obsidianOpen) else { return fallback(authority, target: target, rule: .obsidianOpen) }
            if matchingAction(text, target: target) { return .allow }
            if target.hasSuffix(".md"), matchingAction(text, target: String(target.dropLast(3))) { return .allow }
            if let settings = context.obsidian, let daily = try? DailyTarget.relativePath(settings: settings),
               target == daily, isDailyRequest(text), dailyOpening(text) { return .allow }
            return fallback(authority, target: target, rule: .obsidianOpen)
        case .youtubeSearch:
            guard let query = argument("query"), containsYouTube(maskQuotes(text)) else { return .deny }
            guard authority.allows(.youtubeSearch) else { return fallback(authority, target: query, rule: .youtubeSearch) }
            return matchingAction(text, target: query, presentation: true, includeSearch: true) ? .allow : fallback(authority, target: query, rule: .youtubeSearch)
        case .dailyNote:
            guard authority.allows(.dailyNote), isDailyRequest(text) else { return .deny }
            if arguments.values["open"] == .boolean(true) && !dailyOpening(text) { return .deny }
            return .allow
        case .memory:
            guard authority.allows(.memory), let intent = context.memoryIntent else { return .deny }
            switch intent {
            case .editRecord, .forgetRecord, .setEnabled:
                return .allow
            default:
                return MemoryIntent.parse(authority.text) == intent ? .allow : .deny
            }
        case .shell:
            guard let command = argument("command"), authority.allows(.shell) else { return .deny }
            return actionSegments(text).contains { segment in
                CommandVerb.executionSubject(maskQuotes(segment)) != nil &&
                    CommandVerb.explicitShellCommand(segment) == command
            } ? .allow : .deny
        case .task:
            guard authority.allows(.task), let rawAction = argument("action"),
                  let action = TaskAction(rawValue: rawAction) else { return .deny }
            return TaskIntent.parse(authority.text).contains(action) ? .allow : .deny
        case .reminder:
            guard authority.allows(.reminder), let rawAction = argument("action"),
                  let action = ReminderAction(rawValue: rawAction) else { return .deny }
            let visible = maskQuotes(authority.text)
            let parsed = ReminderIntent.parse(visible)
            if parsed.contains(action) { return .allow }
            // A follow-up such as "перенеси на 21 ноября" or "готово" may omit
            // the noun. It is allowed only against the last confirmed reminder
            // result in this conversation, and the current text must still
            // contain the explicit action verb.
            guard ReminderIntent.hasActionVerb(visible, action),
                  let target = context.reminderTarget else { return .deny }
            if let rawID = argument("itemID") {
                guard let itemID = UUID(uuidString: rawID), itemID == target.itemID else { return .deny }
            }
            return .allow
        }
    }

    /// An unrecognised effect with a concrete, user-mentioned target may ask
    /// for approval instead of silently acting or silently refusing. Explicit
    /// chat, questions and negated/incorrect effects stay denied.
    private static func fallback(_ authority: UserToolAuthority, target: String,
                                 rule: ToolAuthorityRule) -> ToolAuthorityDecision {
        guard authority.intent == .unclear else { return .deny }
        guard targetMentioned(target, authority: authority) else { return .deny }
        return .confirm
    }

    private static func targetMentioned(_ target: String, authority: UserToolAuthority) -> Bool {
        if containsAuthorizedTarget(target, in: authority.fullText) { return true }
        guard let canonical = canonicalURL(target), let url = URL(string: canonical) else { return false }
        if authority.urls.contains(where: { canonicalURL($0) == canonical }) { return true }
        let noScheme = url.absoluteString
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
        return containsAuthorizedTarget(noScheme, in: authority.fullText)
    }

    private static func canonicalURL(_ value: String) -> String? {
        guard let url = try? DesktopLinkAction.validatedURL(value),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        if (components.scheme == "http" && components.port == 80)
            || (components.scheme == "https" && components.port == 443) { components.port = nil }
        if components.path.isEmpty { components.path = "/" }
        return components.string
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
    static func maskQuotes(_ text: String) -> String {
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
