import Foundation

/// An app-owned effect operation. The model's tool-call id is only an attempt
/// identifier; it never creates a new logical operation by itself.
public struct TaskOperation: Sendable, Equatable {
    public enum State: String, Sendable, Equatable {
        case attempted, confirmed, failed
    }

    public let id: String
    public let signature: String
    public let tool: String
    public let target: String
    public var state: State
    public var attempts: Int

    public init(id: String = UUID().uuidString, signature: String, tool: String, target: String,
                state: State = .attempted, attempts: Int = 1) {
        self.id = id
        self.signature = signature
        self.tool = tool
        self.target = target
        self.state = state
        self.attempts = attempts
    }
}

/// A typed continuation of one user task. It never stores assistant prose as
/// authority; `originalText`, effects and targets come from the user or from
/// actual tool results. Cancelled or new-chat tasks are discarded by the caller.
public struct ToolTaskState: Sendable, Equatable {
    public enum Pending: Sendable, Equatable {
        case path(ToolWriteTarget)
        case fileChoice(paths: [String])
        case memoryChoice(records: [MemoryRecord])
    }

    public let originalText: String
    public let effects: Set<ToolAuthorityRule>
    public let filePaths: Set<String>
    public let directoryPaths: Set<String>
    public let urls: Set<String>
    public let completed: [String]
    public let remaining: [String]
    public let operations: [TaskOperation]
    public let pending: Pending?

    public init(originalText: String, effects: Set<ToolAuthorityRule>,
                filePaths: Set<String> = [], directoryPaths: Set<String> = [], urls: Set<String> = [],
                completed: [String] = [], remaining: [String] = [], operations: [TaskOperation] = [],
                pending: Pending? = nil) {
        self.originalText = originalText
        self.effects = effects
        self.filePaths = filePaths
        self.directoryPaths = directoryPaths
        self.urls = urls
        self.completed = completed
        self.remaining = remaining
        self.operations = operations
        self.pending = pending
    }
}

/// The effect vocabulary of one user request. It is deliberately small and
/// independent of tool names: explicit verbs and a closed grammar of desired
/// states. Unknown wording produces no effects and goes through confirmation
/// or clarification, never through an implicit grant.
public struct UserRequestContext: Sendable, Equatable {
    public let text: String
    public let effects: Set<ToolAuthorityRule>
    public let filePaths: Set<String>
    public let directoryPaths: Set<String>
    public let urls: Set<String>
    public let desiredState: Bool

    public init(text: String) {
        let visible = ToolAuthorization.maskQuotes(text)
        let lower = visible.lowercased()
        // Quoted text is data, not an instruction or a target. This matches
        // the authorization boundary: a path inside an injected quotation
        // cannot extend the write scope.
        let paths = WriteScope.mentionedPaths(in: visible)
        var effects: Set<ToolAuthorityRule> = []
        var files: Set<String> = []
        var directories: Set<String> = []
        let urls = Self.urlStrings(in: visible)

        let opening = CommandVerb.containsOpening(visible)
        let presentation = CommandVerb.containsPresentation(visible)
        let writing = CommandVerb.containsWriting(visible)
        let execution = CommandVerb.actionRanges(in: visible).contains { range in
            CommandVerb.executionSubject((visible as NSString).substring(from: range.location)) != nil
        }
        let activation = lower.contains("актив")
            && (lower.contains("сделай") || lower.contains("активир") || lower.contains("переключи"))
        let youtube = lower.contains("youtube") || lower.contains("ютуб")
        let memory = MemoryIntent.parse(text) != nil
        let reminderActions = ReminderIntent.parse(text)
        let taskActions = TaskIntent.parse(text)
        let directoryNoun = Self.has(#"(?<![\p{L}\p{N}_])(?:папк|каталог|директори)[\p{L}]*"#, in: lower)
        let fileNoun = Self.has(#"(?<![\p{L}\p{N}_])(?:файл|заметк|документ|строк|текст|содержим)[\p{L}]*"#, in: lower)
            || lower.contains(".md") || lower.contains(".txt")
        let readSignal = Self.has(#"(?i)(?<![\p{L}\p{N}_])(?:видеть|посмотр|прочит|прочти|покаж|узнать)(?![\p{L}\p{N}_])"#, in: lower)
        let desired = Self.has(#"(?i)(?<![\p{L}\p{N}_])(?:хочу|хотел[ао]?|хотелось\s+бы|мне\s+бы|пусть|нужн[аоеы]?|нужен|сделай\s+так|сделайте\s+так|как\s+насчёт|давай)(?![\p{L}\p{N}_])"#, in: visible)
            && !CommandVerb.isHowTo(visible) && !CommandVerb.startsNegatedAction(visible)

        if opening || presentation || activation {
            effects.formUnion([.openFile, .reveal, .openURL, .openSite, .openApplication,
                               .openApplicationNamed, .obsidianOpen])
        }
        if youtube && (opening || presentation || activation || CommandVerb.startsAction(visible)) {
            effects.insert(.youtubeSearch)
        }
        if writing {
            let fileLike = paths.filter { URL(fileURLWithPath: $0).lastPathComponent.contains(".") }
            let directoryLike = paths.filter { !URL(fileURLWithPath: $0).lastPathComponent.contains(".") }
            if directoryNoun {
                effects.insert(.directoryWrite)
                directories.formUnion(directoryLike)
            }
            if !directoryNoun || fileNoun {
                effects.insert(.fileWrite)
                files.formUnion(fileLike.isEmpty && !directoryNoun ? paths : fileLike)
            }
            if DailyTarget.isDailyRequest(visible) {
                effects.insert(.dailyNote)
            }
        } else if desired && (fileNoun || directoryNoun) {
            if directoryNoun {
                effects.insert(.directoryWrite)
                directories.formUnion(paths)
            }
            if fileNoun && !directoryNoun && !readSignal {
                effects.insert(.fileWrite)
                files.formUnion(paths)
            }
            if DailyTarget.isDailyRequest(visible) {
                effects.insert(.dailyNote)
            }
        }
        if desired {
            if !urls.isEmpty && (opening || presentation || lower.contains("страниц") || lower.contains("браузер")
                || lower.contains("ссылк") || lower.contains("появ")) {
                effects.formUnion([.openURL, .openSite])
            }
        }
        if execution { effects.insert(.shell) }
        if memory { effects.insert(.memory) }
        if !reminderActions.isEmpty || ReminderIntent.hasAnyActionVerb(text) { effects.insert(.reminder) }
        if !taskActions.isEmpty || TaskIntent.hasAnyActionVerb(text) { effects.insert(.task) }

        self.text = text
        self.effects = effects
        self.filePaths = files
        self.directoryPaths = directories
        self.urls = urls
        self.desiredState = desired
    }

    public func allows(_ rule: ToolAuthorityRule) -> Bool { effects.contains(rule) }

    public static func urlStrings(in text: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)https?://[^\s<>"'`]+"#) else { return [] }
        let ns = text as NSString
        return Set(regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let raw = ns.substring(with: match.range)
                .trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?)]}›»"))
            return (try? DesktopLinkAction.validatedURL(raw))?.absoluteString
        })
    }

    private static func has(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// Only explicit ordinal/cancel replies can select a pending candidate.
public enum ChoiceReply: Equatable, Sendable {
    case selected(Int), cancel, unrelated

    private static let ordinals = [
        ["первый", "первая", "первое"], ["второй", "вторая", "второе"],
        ["третий", "третья", "третье"], ["четвёртый", "четвертый", "четвёртая", "четвертая"],
        ["пятый", "пятая"], ["шестой", "шестая"], ["седьмой", "седьмая"],
        ["восьмой", "восьмая"], ["девятый", "девятая"], ["десятый", "десятая"],
    ]

    public static func parse(_ text: String, count: Int) -> ChoiceReply {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while let last = value.last, " .!".contains(last) { value.removeLast() }
        if ["отмена", "отмени", "отменить"].contains(value) { return .cancel }
        let number = Int(value) ?? ordinals.firstIndex(where: { $0.contains(value) }).map { $0 + 1 }
        guard let number, number > 0, number <= count else { return .unrelated }
        return .selected(number - 1)
    }

    /// Find a single ordinal reference inside a longer sentence
    /// ("а теперь открой второй файл").
    public static func reference(in text: String, count: Int) -> Int? {
        let lower = text.lowercased()
        if let number = Int(lower.trimmingCharacters(in: .whitespacesAndNewlines).prefix(while: \.isNumber)),
           number > 0, number <= count { return number - 1 }
        for (index, forms) in ordinals.enumerated() where index < count {
            for form in forms {
                let pattern = #"(?<![\p{L}\p{N}_])"# + NSRegularExpression.escapedPattern(for: form) + #"(?![\p{L}\p{N}_])"#
                if lower.range(of: pattern, options: .regularExpression) != nil { return index }
            }
        }
        return nil
    }
}

/// References are read from actual user messages and tool results, never from
/// assistant prose. This keeps a model statement from becoming a target.
public enum HistoryReferences {
    private struct Call {
        let id: String?
        let name: String
        let arguments: [String: ToolValue]
        let result: ToolValue?
    }

    public static func lastReadPath(in history: ConversationHistory) -> String? {
        calls(in: history).reversed().first { $0.name == "read_text" && $0.result != nil }
            .flatMap { $0.arguments["path"]?.stringValue }
    }

    public static func lastListedPaths(in history: ConversationHistory) -> [String]? {
        for call in calls(in: history).reversed() where call.name == "find_files" {
            guard case let .object(fields)? = call.result, case let .array(values)? = fields["paths"] else { continue }
            let paths = values.compactMap { $0.stringValue }.filter { $0.hasPrefix("/") }
            if !paths.isEmpty { return paths }
        }
        return nil
    }

    public static func lastUserURL(in history: ConversationHistory) -> String? {
        for turn in history.turns.reversed() {
            guard let user = turn.first, user.role == "user" else { continue }
            let urls = UserRequestContext.urlStrings(in: ToolAuthorization.maskQuotes(user.content))
            if urls.count == 1 { return urls.first }
        }
        return nil
    }

    public static func lastFileTarget(in history: ConversationHistory) -> String? {
        for call in calls(in: history).reversed() {
            guard ["read_text", "write_text", "write_txt", "daily_note"].contains(call.name),
                  let path = call.arguments["path"]?.stringValue, path.hasPrefix("/") else { continue }
            return path
        }
        return lastUserPath(in: history)
    }

    /// A user reference can point at a path the user already named, even when
    /// no tool result exists yet.
    public static func lastUserPath(in history: ConversationHistory) -> String? {
        for turn in history.turns.reversed() {
            guard let user = turn.first, user.role == "user" else { continue }
            let paths = Set(WriteScope.mentionedPaths(in: user.content))
            if paths.count == 1 { return paths.first }
        }
        return nil
    }

    /// Fallback for a single concrete target shown in the immediately previous
    /// assistant turn. This identifies a target only; the current user request
    /// still grants the action, and no assistant prose is treated as approval.
    public static func lastAssistantPath(in history: ConversationHistory) -> String? {
        guard let turn = history.turns.last, let answer = turn.last, answer.role == "assistant" else { return nil }
        let paths = Set(WriteScope.mentionedPaths(in: answer.content))
        return paths.count == 1 ? paths.first : nil
    }

    public static func lastAssistantListedPaths(in history: ConversationHistory) -> [String]? {
        guard let turn = history.turns.last, let answer = turn.last, answer.role == "assistant" else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"(?m)^\s*([0-9]+)[.)]\s+(/[^\r\n]+?)\s*$"#) else { return nil }
        let ns = answer.content as NSString
        let matches = regex.matches(in: answer.content, range: NSRange(location: 0, length: ns.length))
        guard matches.count >= 2, matches.count <= 20 else { return nil }
        var paths: [String] = []
        for (index, match) in matches.enumerated() {
            guard Int(ns.substring(with: match.range(at: 1))) == index + 1 else { return nil }
            let path = ns.substring(with: match.range(at: 2))
                .trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?)]}›»"))
            guard path.hasPrefix("/") else { return nil }
            paths.append(path)
        }
        return paths
    }

    private static func calls(in history: ConversationHistory) -> [Call] {
        var calls: [Call] = []
        for turn in history.turns {
            var pending: [Call] = []
            for message in turn {
                if let toolCalls = message.toolCalls {
                    for toolCall in toolCalls {
                        pending.append(Call(id: toolCall.id, name: toolCall.function.name,
                                            arguments: toolCall.function.arguments, result: nil))
                    }
                }
                if message.role == "tool", let name = message.toolName,
                   let index = pending.lastIndex(where: { $0.name == name && ($0.id == message.toolCallID || $0.id == nil) }) {
                    let old = pending[index]
                    let value = message.content.data(using: .utf8)
                        .flatMap { try? JSONDecoder().decode(ToolValue.self, from: $0) }
                    pending[index] = Call(id: old.id, name: old.name, arguments: old.arguments, result: value)
                }
            }
            calls.append(contentsOf: pending)
        }
        return calls
    }
}

private extension ToolValue {
    var stringValue: String? {
        if case let .string(value) = self { return value }
        return nil
    }
}
