import Foundation

public protocol OllamaChatting: Sendable {
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage
}
public protocol OllamaStreaming: OllamaChatting {
    func streamChat(messages: [OllamaMessage], settings: ModelSettings,
                    onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage
}
extension OllamaClient: OllamaStreaming {}

public protocol ToolInvoking: Sendable {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue
}
extension ToolRunner: ToolInvoking {}

public enum ToolLoopError: Error, LocalizedError, Sendable {
    case tooManyRounds, tooManyCalls, repeatedCall, invalidModelReply
    case declined, repeatedFailure(String), unverifiedTarget, disallowedTool(String), repeatedDialogueExample
    case missingParent(String, creationAuthorized: Bool)
    public var errorDescription: String? {
        switch self {
        case .tooManyRounds, .tooManyCalls, .repeatedCall: "Модель превысила ограничение вызовов функций. Некоторые действия могли уже выполниться; проверьте журнал перед повтором."
        case .unverifiedTarget: "Не удалось достоверно определить цель. Укажите точное название или адрес."
        case .disallowedTool(let name): "Функция \(name) не относится к текущему запросу. Выполнение остановлено."
        case .declined: "Действие отменено пользователем. Некоторые предыдущие действия могли уже выполниться; проверьте журнал."
        case .repeatedFailure(let name): "Функция \(name) повторно завершилась ошибкой. Выполнение остановлено; проверьте журнал: предыдущие действия могли уже выполниться."
        case .invalidModelReply: "Модель вернула пустой или некорректный ответ."
        case .repeatedDialogueExample: "Не удалось сформулировать ответ без повторения примера. Попробуй ещё раз."
        case .missingParent(let path, let authorized):
            authorized
                ? "Родительская папка отсутствует; её создание разрешено запросом: \(path)."
                : "Родительская папка отсутствует. Создание не подтверждено текущим запросом; уточните путь."
        }
    }
}

private struct ShellExitError: Error, LocalizedError {
    let code: Int
    var errorDescription: String? { "Команда завершилась с кодом \(code). Она могла частично выполниться; проверь журнал." }
}

public enum ToolTaskStatus: String, Sendable {
    case answered, needsClarification, partial, failed
}

public struct ToolLoopResult: Sendable {
    public let reply: String
    public let turn: [OllamaMessage]
    /// Number of recovery requests used for this user turn (0 or 1).
    public let recoveries: Int
    /// A typed continuation for a missing path or a pending candidate choice.
    public let pending: ToolTaskState?
    /// Effects confirmed by actual tool results in this turn.
    public let completed: [String]
    /// Typed request targets that were not confirmed.
    public let remaining: [String]
    public let status: ToolTaskStatus
    public init(reply: String, turn: [OllamaMessage], recoveries: Int = 0,
                pending: ToolTaskState? = nil, completed: [String] = [],
                remaining: [String] = [], status: ToolTaskStatus = .answered) {
        self.reply = reply
        self.turn = turn
        self.recoveries = recoveries
        self.pending = pending
        self.completed = completed
        self.remaining = remaining
        self.status = status
    }
}

public struct IntentChoiceRequired: Error, Sendable {
    public init() {}
}

public enum PendingChoice: Sendable {
    case website(WebsiteChoiceRequired)
    case application(ApplicationChoiceRequired)
}

public struct PartialChoiceError: Error, LocalizedError, Sendable {
    public let completed: [String]
    public let choice: PendingChoice
    public init(completed: [String], choice: PendingChoice) {
        self.completed = completed; self.choice = choice
    }
    public var errorDescription: String? {
        let status = completed.isEmpty ? "" : "Уже выполнено: \(completed.joined(separator: "; ")). "
        return status + "Требуется выбор цели. Предыдущие результаты сохранены."
    }
}

public struct PartialExecutionError: Error, LocalizedError, Sendable {
    public let completed: [String]
    public let remaining: [String]
    public let task: ToolTaskState?
    public let reason: String
    public let cancelled: Bool
    public init(completed: [String], remaining: [String] = [], task: ToolTaskState? = nil,
                reason: String, cancelled: Bool = false) {
        self.completed = completed; self.remaining = remaining; self.task = task
        self.reason = reason; self.cancelled = cancelled
    }
    public var errorDescription: String? {
        let status = completed.isEmpty ? "" : "Выполнено: \(completed.joined(separator: "; ")). "
        let left = remaining.isEmpty ? "" : "Осталось: \(remaining.joined(separator: "; ")). "
        if cancelled {
            return "Запрос остановлен. \(status)\(left)Остальные шаги не подтверждены. \(reason)"
        }
        return "\(status)\(left)Остальные шаги не подтверждены. \(reason) Не повторяй запись без проверки."
    }
}

public struct ToolLoop: Sendable {
    private let model: any OllamaChatting
    private let runner: any ToolInvoking
    private let registry: ToolRegistry
    private let plan: @Sendable (String) -> Set<String>
    private let selectionMode: ToolSelectionMode
    public init(model: any OllamaChatting, runner: any ToolInvoking, registry: ToolRegistry = .builtins,
                plan: (@Sendable (String) -> Set<String>)? = nil,
                selectionMode: ToolSelectionMode? = nil) {
        self.model = model; self.runner = runner
        self.registry = registry
        self.plan = plan ?? { ToolPlan.names(for: $0, registry: registry) }
        // Production uses the measured group selector. A and legacy remain
        // explicit test modes; there is no UI switch.
        self.selectionMode = selectionMode ?? (plan == nil ? .groups : .legacy)
    }
    private static func attachmentNotice(_ attachments: [ChatAttachment]) -> String {
        guard !attachments.isEmpty else { return "" }
        let kinds = Set(attachments.map(\.kind.rawValue)).sorted().joined(separator: ", ")
        return "\nAttachments are already locally processed and available (\(kinds)). Do not claim they are absent and do not refuse to process them. For audio and documents, do not paraphrase facts or add conclusions when asked to transcribe or summarize; output the exact text or values."
    }

    private static let finalAnswerDirective = "\nНапиши финальный ответ в поле content, не в thinking. Не вызывай инструменты повторно без необходимости."
    private static let actionFinalAnswerDirective = "\nИнструмент уже выполнен. " + finalAnswerDirective

    private static func isThinkingOnly(_ message: OllamaMessage) -> Bool {
        (message.toolCalls?.isEmpty ?? true)
            && message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !(message.thinking ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func needsFinalRetry(_ message: OllamaMessage) -> Bool {
        (message.toolCalls?.isEmpty ?? true)
            && (message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || message.truncated)
    }

    private static func userMentioned(_ value: String, in text: String) -> Bool {
        if value.lowercased().hasPrefix("http://") || value.lowercased().hasPrefix("https://") {
            let punctuation = CharacterSet(charactersIn: "()[]<>«»\"',")
            return text.components(separatedBy: .whitespacesAndNewlines).contains {
                $0.trimmingCharacters(in: punctuation).caseInsensitiveCompare(value) == .orderedSame
            }
        }
        let escaped = NSRegularExpression.escapedPattern(for: value)
        let pattern = "(?<![\\p{L}\\p{N}_])" + escaped + "(?![\\p{L}\\p{N}_])"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func applicationLookupSubject(_ text: String) -> String? {
        if let range = text.range(of: #"[«"“]([^»"”]+)[»"”]"#, options: .regularExpression) {
            let quoted = String(text[range])
            let value = String(quoted.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        let lower = text.lowercased()
        let markers = ["установлен ли ", "установлена ли ", "установлено ли ", "есть ли у меня ", "есть ли "]
        for marker in markers {
            guard let range = lower.range(of: marker) else { continue }
            var value = String(text[range.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            if value.lowercased().hasPrefix("приложение ") {
                value = String(value.dropFirst("приложение ".count))
            }
            if !value.isEmpty { return value }
        }
        return nil
    }

    private func localSystemAction(_ text: String) -> (String, [String: ToolValue])? {
        let lower = text.lowercased()
        guard !CommandVerb.containsOpening(text), !CommandVerb.startsWriting(text),
              CommandVerb.executionSubject(text) == nil else { return nil }
        if lower.contains("процесс") || lower.contains("топ ") {
            let sort = lower.contains("памят") && !lower.contains("cpu") ? "memory" : "cpu"
            let numbers = lower.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            let limit = min(50, max(1, numbers.first ?? 5))
            return ("top_processes", ["sort": .string(sort), "limit": .integer(limit)])
        }
        if ["памят", "оперативн", "диск", "место", "батаре", "заряд", "аккумулятор", "cpu", "нагруз", "температур"].contains(where: { lower.contains($0) }) {
            return ("system_stats", [:])
        }
        return nil
    }

    /// A reply to a path question must be a single path, optionally quoted.
    /// It cannot contain a new action or an injected instruction.
    private static func pathReply(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 4096,
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !trimmed.contains("\n"), !trimmed.contains("\r") else { return nil }
        let quoted = trimmed.count >= 2 && (trimmed.first == "\"" || trimmed.first == "«" || trimmed.first == "“")
            && (trimmed.last == "\"" || trimmed.last == "»" || trimmed.last == "”")
        let candidate = quoted ? String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces) : trimmed
        guard candidate.hasPrefix("/") || candidate.hasPrefix("~/") else { return nil }
        guard candidate.count <= 4096 else { return nil }
        return candidate
    }

    private static func isAuthorizationDenial(_ error: ToolRunnerError) -> Bool {
        switch error {
        case .unrequestedEffect: return true
        default: return false
        }
    }

    private static func blockedReply(name: String, completed: [String], truncated: Bool) -> String {
        var parts = ["Действие \(name) не разрешено текущим запросом; оно не выполнено."]
        if !completed.isEmpty { parts.append("Уже сделано: " + completed.joined(separator: "; ") + ".") }
        if truncated { parts.append("Вывод инструмента сокращён.") }
        return parts.joined(separator: "\n")
    }

    private static func openingRefersToCompletedWrite(_ text: String) -> Bool {
        guard let range = CommandVerb.openingRanges(in: text).last else { return false }
        let subject = (text as NSString).substring(from: range.upperBound)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let value = subject.lowercased()
        return ["его", "её", "ее", "этот файл", "эту заметку", "этот документ",
                "файл", "документ", "заметку", "созданный файл"].contains(value)
    }

    private static func operationSignature(_ name: String, _ arguments: [String: ToolValue]) -> String {
        var normalized = arguments
        if name == "write_text" { normalized.removeValue(forKey: "version") }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(ToolValue.object(normalized))) ?? Data()
        return name + ":" + String(decoding: data, as: UTF8.self)
    }

    private static func explicitOccurrences(_ text: String, tool: String, target: String) -> Int {
        // A multiplier belongs to its action clause, not to every effect in
        // the request ("append once and read twice" must not append twice).
        let masked = ToolAuthorization.maskQuotes(text).lowercased()
        let ranges = CommandVerb.actionRanges(in: masked)
        let ns = masked as NSString
        let clauses = ranges.enumerated().map { index, range in
            ns.substring(with: NSRange(location: range.location,
                length: (index + 1 < ranges.count ? ranges[index + 1].location : ns.length) - range.location))
        }
        let candidates = clauses.filter { clause in
            if tool == "write_text" || tool == "write_txt" { return CommandVerb.containsWriting(clause) }
            if tool == "create_directory" { return CommandVerb.containsWriting(clause) && clause.contains("папк") }
            return false
        }
        guard let clause = candidates.first(where: { $0.contains(target.lowercased()) })
            ?? (candidates.count == 1 ? candidates.first : nil) else { return 1 }
        if let range = clause.range(of: #"(\d+)\s*(?:раз|раза)"#, options: .regularExpression) {
            let digits = clause[range].prefix(while: \.isNumber)
            if let value = Int(digits), value > 0 { return value }
        }
        for (word, value) in [("дважды", 2), ("трижды", 3), ("четырежды", 4)] where clause.contains(word) {
            return value
        }
        return 1
    }

    private static func continuationTask(text: String, effectiveTask: ToolTaskState?,
                                         authority: UserToolAuthority, completed: [String],
                                         remaining: [String], operations: [TaskOperation],
                                         pending: ToolTaskState.Pending? = nil) -> ToolTaskState {
        ToolTaskState(originalText: effectiveTask?.originalText ?? text,
                      effects: authority.request.effects.union(authority.inheritedEffects),
                      filePaths: authority.filePaths, directoryPaths: authority.directoryPaths,
                      urls: authority.urls, completed: completed, remaining: remaining,
                      operations: operations, pending: pending)
    }

    private static func outcomeStatus(route: RequestIntent, completed: [String], remaining: [String],
                                      unresolved: [String: String], diagnostics: [String: String]) -> ToolTaskStatus {
        if !remaining.isEmpty || (!completed.isEmpty && !unresolved.isEmpty) {
            if !completed.isEmpty { return .partial }
            return route == .unclear || route == .question ? .needsClarification : .failed
        }
        if !completed.isEmpty { return .answered }
        if !unresolved.isEmpty || !diagnostics.isEmpty { return .failed }
        switch route {
        case .conversation, .question: return .answered
        case .unclear: return .needsClarification
        case .action: return .failed
        }
    }

    private static func openedAfterWrite(_ file: String, completed: [String]) -> Bool {
        completed.contains { $0.hasPrefix("write_text — \(file)") || $0.hasPrefix("write_txt — \(file)") }
    }

    private static func remainingTargets(_ authority: UserToolAuthority, completed: [String]) -> [String] {
        func done(_ prefix: String, _ target: String) -> Bool {
            let count = completed.filter { $0 == "\(prefix) — \(target)" }.count
            return count >= explicitOccurrences(authority.fullText, tool: prefix, target: target)
        }
        var remaining: [String] = []
        for directory in authority.directoryPaths.sorted() where authority.allows(.directoryWrite) {
            if !done("create_directory", directory) { remaining.append("create_directory — \(directory)") }
        }
        let masked = ToolAuthorization.maskQuotes(authority.fullText).lowercased()
        for file in authority.filePaths.sorted() {
            if authority.allows(.fileWrite), !done("write_text", file), !done("write_txt", file) {
                remaining.append("write_text — \(file)")
            }
            let openedByRequest = masked.contains(file.lowercased()) || openedAfterWrite(file, completed: completed)
            if authority.allows(.openFile), openedByRequest, !done("open_file", file) {
                remaining.append("open_file — \(file)")
            }
            if authority.allows(.reveal), CommandVerb.containsPresentation(masked),
               !CommandVerb.containsOpening(masked), !done("reveal_in_finder", file) {
                remaining.append("reveal_in_finder — \(file)")
            }
        }
        for url in authority.urls.sorted() where authority.allows(.openURL) {
            if !done("open_url", url) && !done("open_site", url) { remaining.append("open_url — \(url)") }
        }
        return remaining
    }

    private static func openingRefersToDailyNote(_ text: String) -> Bool {
        guard let range = CommandVerb.openingRanges(in: ToolAuthorization.maskQuotes(text)).last else { return false }
        let subject = (text as NSString).substring(from: range.upperBound)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return subject.isEmpty || ["её", "ее", "заметку", "daily", "дневник", "сегодняшнюю заметку"].contains(subject.lowercased())
    }

    private static func hasConditionalClause(_ text: String) -> Bool {
        let masked = ToolAuthorization.maskQuotes(text).lowercased()
        return ["если", "при условии", "только если", "в случае"].contains { masked.contains($0) }
    }

    private static func paths(from value: ToolValue) -> [String] {
        guard case let .object(fields) = value, case let .array(values)? = fields["paths"] else { return [] }
        return values.compactMap { item in
            guard case let .string(path) = item, path.hasPrefix("/") else { return nil }
            return path
        }
    }

    private func formatLocalSystem(name: String, value: ToolValue) -> String {
        func percent(_ item: ToolValue?) -> String {
            switch item {
            case .number(let number): return String(format: "%.1f%%", number)
            case .integer(let number): return "\(number)%"
            default: return "нет данных"
            }
        }
        func bytes(_ item: ToolValue?) -> String {
            guard case let .integer(number)? = item else { return "нет данных" }
            return ByteCountFormatter.string(fromByteCount: Int64(number), countStyle: .memory)
        }
        if name == "system_stats", case let .object(fields) = value {
            var lines = ["CPU: \(percent(fields["cpu_percent"]))",
                         "RAM: \(bytes(fields["memory_used_bytes"])) из \(bytes(fields["memory_total_bytes"]))",
                         "Диск: свободно \(bytes(fields["disk_available_bytes"])) из \(bytes(fields["disk_total_bytes"]))"]
            if fields["battery_percent"] != .null {
                let power = fields["on_battery"] == .boolean(true) ? " · от батареи" : ""
                lines.append("Батарея: \(percent(fields["battery_percent"]))\(power)")
            }
            return lines.joined(separator: "\n")
        }
        if name == "top_processes", case let .array(items) = value {
            guard !items.isEmpty else { return "Процессы не найдены." }
            return items.compactMap { item -> String? in
                guard case let .object(fields) = item, case let .string(process)? = fields["name"],
                      case let .integer(pid)? = fields["pid"] else { return nil }
                return "\(process) (\(pid)) · CPU \(percent(fields["cpu_percent"])) · RAM \(bytes(fields["memory_bytes"]))"
            }.joined(separator: "\n")
        }
        guard let data = try? JSONEncoder().encode(value) else { return "Результат недоступен." }
        return String(decoding: data, as: UTF8.self)
    }

    private func isInsideVault(_ path: String, boundary: FileTarget) -> Bool {
        guard path.hasPrefix("/") else { return true }
        let resolved = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = boundary.resolvedPath == "/" ? "/" : boundary.resolvedPath + "/"
        return resolved == boundary.resolvedPath || resolved.hasPrefix(prefix)
    }

    private func clearSupersededReadFailures(unresolved: inout [String: String],
                                             diagnostics: inout [String: String]) {
        let readNames = Set(registry.tools.filter { $0.value.definition.risk == .read }.keys)
        for key in Array(unresolved.keys) {
            let tool = key.split(separator: ":", maxSplits: 1).first.map(String.init) ?? key
            guard readNames.contains(tool) else { continue }
            diagnostics[key] = unresolved[key]
            unresolved.removeValue(forKey: key)
        }
    }

    private func aggregate(reply: String, notes: [String], completed: [String],
                           unresolved: [String: String], diagnostics: [String: String],
                           outputTruncated: Bool, actionRoute: Bool) -> String {
        let model = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let checked = completed.isEmpty ? "" : "Проверенные действия: " + completed.joined(separator: "; ") + "."
        var parts: [String] = []
        if !unresolved.isEmpty {
            let details = unresolved.keys.sorted().map { "\($0): \(unresolved[$0]!)" }.joined(separator: "; ")
            let successLines = [notes.joined(separator: "\n"), checked].filter { !$0.isEmpty }.joined(separator: "\n")
            parts.append("Не удалось выполнить: \(details).")
            if !successLines.isEmpty { parts.append("Уже выполнено:\n\(successLines)") }
            if !model.isEmpty && !ActionClaimPolicy.claimsPerformed(model) { parts.append(model) }
        } else if !notes.isEmpty {
            if !model.isEmpty { parts.append(model) }
            parts.append(notes.joined(separator: "\n"))
            if completed.count > 1 { parts.append(checked) }
        } else if completed.count > 1 {
            if !model.isEmpty { parts.append(model) }
            parts.append(checked)
        } else if actionRoute && completed.isEmpty && notes.isEmpty && ActionClaimPolicy.claimsPerformed(model) {
            parts.append("Не подтверждено: действие не выполнено ни одним инструментом. Модель сообщила: \(model)")
        } else {
            parts.append(model)
        }
        if !diagnostics.isEmpty {
            let details = diagnostics.keys.sorted().map { "\($0): \(diagnostics[$0]!)" }.joined(separator: "; ")
            parts.append("Диагностика (не влияет на итог): \(details)")
        }
        if outputTruncated { parts.append("Вывод инструмента сокращён.") }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func semanticChoice(text: String, applications: any ApplicationTargetPort,
                                settings: ModelSettings) async throws -> ApplicationChoiceRequired? {
        let subject = CommandVerb.openingSubject(text) ?? text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let attempts = [
            ("Расшифруй сокращение как название сервиса или приложения. Ответь одним официальным названием без объяснений. Если не знаешь, ответь UNKNOWN.", subject),
            ("Назови одно наиболее вероятное официальное имя приложения macOS для запроса пользователя. Ответь только названием приложения, без пояснений. Если не знаешь, ответь UNKNOWN.", text)
        ]
        for (prompt, query) in attempts {
            do {
                let proposed = try await model.chat(messages: [OllamaMessage(role: "system", content: prompt),
                                                              OllamaMessage(role: "user", content: query)], tools: [], settings: settings)
                let name = proposed.content.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'«».")))
                guard proposed.toolCalls?.isEmpty != false, !name.isEmpty, name.count <= 100,
                      !name.contains(where: \.isNewline), name.uppercased() != "UNKNOWN" else { continue }
                let candidates = await applications.findApplications(named: name)
                if candidates.inaccessibleDirectories.isEmpty, !candidates.candidates.isEmpty {
                    return ApplicationChoiceRequired(name: name, candidates: candidates.candidates)
                }
            } catch is CancellationError { throw CancellationError() }
            catch { continue }
        }
        return nil
    }

    public func run(text: String, history: ConversationHistory, summary: ContextSummary? = nil,
                    settings: ModelSettings,
                    context: ToolContext, targetLedger: ConversationTargetLedger = .init(),
                    speechStyle: String? = nil, identity: String? = nil, userName: String? = nil,
                    intent: RequestIntent? = nil, task: ToolTaskState? = nil, conversationGuidance: String? = nil,
                    dialogueExamples: [CharacterDialogueExample]? = nil, personaEnabled: Bool = true,
                    attachments: [ChatAttachment] = [],
                    thinkingOverride: ThinkingMode? = nil,
                    onThinking: (@Sendable (ThinkingDecision) async -> Void)? = nil,
                    onDelta: (@Sendable (String) async -> Void)? = nil,
                    onEstimate: (@Sendable (Int) async -> Void)? = nil,
                    onContextPlan: (@Sendable (ContextEstimate) async -> Void)? = nil,
                    onTelemetry: (@Sendable (OllamaTelemetry) async -> Void)? = nil,
                    onProgress: (@Sendable () async -> Void)? = nil,
                    onChoice: (@Sendable (PendingChoice, [String]) async throws -> ToolValue)? = nil) async throws -> ToolLoopResult {
        try ConversationHistory.validateUserText(text)
        func requestMessages(system: String, current: [OllamaMessage], tools: [ToolValue],
                             contextTokens: Int, conversationOnly: Bool = false,
                             numPredict: Int = 512) async throws -> [OllamaMessage] {
            let plan = try history.requestPlan(system: system, current: current, tools: tools,
                                               contextTokens: contextTokens,
                                               conversationOnly: conversationOnly,
                                               numPredict: numPredict, summary: summary)
            await onContextPlan?(plan.estimate)
            return plan.messages
        }
        let userMessage = try AttachmentComposer.userMessage(text: text, attachments: attachments)
        let replyContext = UserRequestContext(text: text)
        let modelToolNames = Set(registry.tools.values.filter { $0.definition.modelVisible }.map(\.definition.name))
        var effectiveTask: ToolTaskState?
        var selectedPath: String?
        var clarifiedPath: String?
        var clarifiedIsDirectory = false

        if let task, intent == nil || intent == .action {
            switch task.pending {
            case .path(let kind):
                if let path = Self.pathReply(text), CommandVerb.actionRanges(in: text).isEmpty {
                    effectiveTask = task
                    clarifiedPath = path
                    clarifiedIsDirectory = kind == .directory
                }
            case .fileChoice(let paths):
                switch ChoiceReply.parse(text, count: paths.count) {
                case .selected(let index): selectedPath = paths[index]
                case .cancel:
                    let reply = "Выбор отменён."
                    return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)],
                                          completed: task.completed)
                case .unrelated: break
                }
            case .memoryChoice, .none:
                // A task can continue after a partial failure without a new
                // pending question. The caller supplies what was confirmed.
                if task.pending == nil, !task.completed.isEmpty { effectiveTask = task }
            }
        }
        if selectedPath == nil,
           let listed = HistoryReferences.lastListedPaths(in: history)
            ?? HistoryReferences.lastAssistantListedPaths(in: history),
           CommandVerb.containsOpening(text), text.lowercased().contains("файл"),
           let index = ChoiceReply.reference(in: text, count: listed.count) {
            selectedPath = listed[index]
        }

        var requestContext = context.authorizingUserRequest(text, selection: intent)
        if let effectiveTask {
            if let clarifiedPath {
                requestContext = context.authorizingUserRequest(text, task: effectiveTask,
                                                                clarifiedPath: clarifiedPath,
                                                                isDirectory: clarifiedIsDirectory)
            } else {
                requestContext = context.authorizingUserRequest(text, task: effectiveTask, reply: replyContext)
            }
        } else if selectedPath == nil {
            switch targetLedger.resolve(text) {
            case .path(let path):
                requestContext = context.authorizingUserRequest(text, selection: intent, referencedFile: path)
            case .ambiguous(let paths):
                let answer = "Какой файл имеется в виду? Укажи полный путь: " + paths.joined(separator: "; ")
                let authority = UserToolAuthority(text: text, selection: intent)
                let pending = ToolTaskState(originalText: text, effects: authority.request.effects,
                                            remaining: ["Уточнить файл"], pending: .path(.file))
                return ToolLoopResult(reply: answer, turn: [userMessage, OllamaMessage(role: "assistant", content: answer)],
                                      pending: pending, remaining: pending.remaining, status: .needsClarification)
            case .none: break
            }
        }
        if requestContext.userAuthority?.referencedFile == nil, selectedPath == nil, effectiveTask == nil {
            let lower = text.lowercased()
            let referenceToFile = ["её", "ее", "его", "это", "этот файл", "эту заметку"].contains { lower.contains($0) }
            if CommandVerb.containsOpening(text), referenceToFile,
               let path = HistoryReferences.lastReadPath(in: history)
                ?? HistoryReferences.lastAssistantPath(in: history) {
                requestContext = context.authorizingUserRequest(text, selection: intent, referencedFile: path)
            } else if CommandVerb.containsOpening(text),
                      ["тот же", "ту же", "этот же", "та же"].contains(where: { lower.contains($0) }),
                      let url = HistoryReferences.lastUserURL(in: history) {
                requestContext = context.authorizingUserRequest(text, referencedURL: url)
            } else if CommandVerb.startsWriting(text),
                      ["туда", "в неё", "в нее", "в него", "в этот файл"].contains(where: { lower.contains($0) }),
                      let path = HistoryReferences.lastReadPath(in: history)
                        ?? HistoryReferences.lastFileTarget(in: history)
                        ?? HistoryReferences.lastAssistantPath(in: history) {
                requestContext = context.authorizingUserRequest(text, selection: intent, referencedFile: path)
            }
        }
        let context = requestContext
        let authority = context.userAuthority ?? UserToolAuthority(text: text, selection: intent)

        if let selectedPath {
            let choiceContext = task.map {
                context.authorizingUserRequest(text, task: $0, clarifiedPath: selectedPath, isDirectory: false)
            } ?? context.authorizingUserRequest(text, selection: intent, referencedFile: selectedPath)
            _ = try await runner.invoke(name: "open_file", arguments: ["path": .string(selectedPath)],
                                        source: .llm, context: choiceContext)
            let reply = "Открыт выбранный файл: \(selectedPath)."
            var completed = effectiveTask?.completed ?? []
            completed.append("open_file — \(selectedPath)")
            return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)],
                                  completed: completed)
        }
        if let url = context.userAuthority?.referencedURL,
           CommandVerb.containsOpening(text), CommandVerb.actionRanges(in: text).count <= 1 {
            _ = try await runner.invoke(name: "open_url", arguments: ["url": .string(url)],
                                        source: .llm, context: context)
            let reply = "Сайт открыт: \(url)."
            return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)],
                                  completed: ["open_url — \(url)"])
        }

        let hasReference = context.userAuthority?.referencedFile != nil || context.userAuthority?.referencedURL != nil
        let route: RequestIntent
        if effectiveTask != nil || hasReference { route = .action } else { route = RequestIntent.classify(text, selection: intent) }
        let howTo = CommandVerb.isHowTo(text)
        let selectionText = effectiveTask?.originalText ?? text
        let legacyPlan = plan(selectionText)
        var planned: Set<String>
        if selectionMode == .legacy, effectiveTask != nil || hasReference {
            planned = ToolSelector.names(mode: .legacy, registry: registry, context: context,
                                         route: route, text: selectionText, legacyPlan: legacyPlan)
        } else if let effectiveTask {
            // A continuation needs the tools of the original task, not every
            // tool in the registry. The full set is for a normal action turn.
            planned = ToolSelector.taskNames(registry: registry, context: context,
                                             effects: effectiveTask.effects.union(authority.inheritedEffects))
            if planned.isEmpty && !effectiveTask.remaining.isEmpty {
                planned = ToolSelector.names(mode: selectionMode, registry: registry, context: context,
                                             route: .action, text: selectionText, legacyPlan: legacyPlan)
            }
        } else if hasReference {
            planned = ToolSelector.taskNames(registry: registry, context: context,
                                             effects: authority.request.effects.union(authority.inheritedEffects))
        } else {
            planned = ToolSelector.names(mode: selectionMode, registry: registry, context: context,
                                         route: route, text: selectionText, legacyPlan: legacyPlan)
        }
        if hasReference {
            if context.userAuthority?.referencedURL != nil {
                planned.formUnion(["open_url", "open_site"].filter { modelToolNames.contains($0) })
            }
            if context.userAuthority?.referencedFile != nil {
                planned.formUnion(["open_file", "reveal_in_finder", "read_text", "write_text", "write_txt"]
                    .filter { modelToolNames.contains($0) })
            }
        }
        if howTo { planned.removeAll() }
        let chatRoute = route == .conversation || (route == .question && (howTo || planned.isEmpty))
        let budget = ModelBudget.resolve(settings: settings, capabilities: settings.capabilities)
        var profileSettings = settings
        profileSettings.temperature = chatRoute ? settings.chatTemperature : settings.actionTemperature
        profileSettings.contextTokens = budget.contextTokens
        profileSettings.numPredict = chatRoute ? budget.numPredictChat : budget.numPredictAction
        let thinking = ThinkingPolicy.decide(text: text, attachments: attachments, history: history,
                                            mode: settings.thinkingMode,
                                            override: thinkingOverride,
                                            capabilities: settings.capabilities)
        profileSettings.think = thinking.enabled
        if let onThinking { await onThinking(thinking) }
        if route == .unclear && CommandVerb.containsAmbiguousAction(text) { throw IntentChoiceRequired() }
        if (route == .question || route == .unclear), authority.request.desiredState, attachments.isEmpty,
           CommandVerb.actionRanges(in: ToolAuthorization.maskQuotes(text)).isEmpty,
           let action = localSystemAction(text),
           registry.tools[action.0]?.definition.modelVisible == true,
           registry.tools[action.0]?.definition.risk == .read {
            let value = try await runner.invoke(name: action.0, arguments: action.1, source: .llm, context: context)
            let answer = formatLocalSystem(name: action.0, value: value)
            let call = OllamaToolCall(function: .init(name: action.0, arguments: action.1))
            let encoded = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
            return ToolLoopResult(reply: answer, turn: [userMessage,
                OllamaMessage(role: "assistant", content: "", toolCalls: [call]),
                OllamaMessage(role: "tool", content: encoded, toolName: action.0, toolCallID: call.id),
                OllamaMessage(role: "assistant", content: answer)])
        }
        if chatRoute {
            let current = [userMessage]
            let personaForRequest = personaEnabled && attachments.isEmpty
            // Qwen3.5 chat has a large prompt-eval cost; keep persona facts but
            // skip rotating examples to stay inside the 3 s first-text budget.
            let examples = personaForRequest && !ThinkingPolicy.isQwen35(settings.name) ? dialogueExamples : nil
            let offset = await DialogueExampleRotation.shared.next(count: min(5, examples?.count ?? 0))
            var system = ConversationPrompt.chat(speechStyle: personaForRequest ? speechStyle : nil,
                                                 identity: personaForRequest ? identity : nil,
                                                 userName: personaForRequest ? userName : nil,
                                                 guidance: personaForRequest ? conversationGuidance : nil,
                                                 examples: examples, exampleOffset: offset)
            system += Self.attachmentNotice(attachments)
            let messages = try await requestMessages(system: system, current: current, tools: [],
                                                       contextTokens: profileSettings.contextTokens, conversationOnly: true,
                                                       numPredict: profileSettings.numPredict)
            if let estimate = try? ConversationHistory.estimateRequestTokens(messages: messages, tools: []) { await onEstimate?(estimate) }
            var answer: OllamaMessage
            let buffered = examples?.isEmpty == false
            if let streaming = model as? any OllamaStreaming, onDelta != nil || onProgress != nil {
                answer = try await streaming.streamChat(messages: messages, settings: profileSettings) { delta in
                    if buffered || onDelta == nil { await onProgress?() }
                    else { await onDelta?(delta) }
                }
            } else {
                answer = try await model.chat(messages: messages, tools: [], settings: profileSettings)
            }
            var recoveryUsed = false
            if Self.needsFinalRetry(answer) {
                try Task.checkCancellation()
                recoveryUsed = true
                let retryBudget = min(budget.maxCompletionTokens, max(4096, profileSettings.numPredict))
                let retrySystem = system + Self.finalAnswerDirective
                let retryMessages = try await requestMessages(system: retrySystem, current: current, tools: [],
                                                                contextTokens: profileSettings.contextTokens, conversationOnly: true,
                                                                numPredict: retryBudget)
                if let estimate = try? ConversationHistory.estimateRequestTokens(messages: retryMessages, tools: []) {
                    await onEstimate?(estimate)
                }
                var retrySettings = profileSettings
                retrySettings.think = false
                retrySettings.numPredict = retryBudget
                answer = try await model.chat(messages: retryMessages, tools: [], settings: retrySettings)
            }
            guard answer.role == "assistant", answer.toolCalls?.isEmpty != false,
                  !answer.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolLoopError.invalidModelReply }
            if DialogueOverlap.stronglyMatches(answer.content, examples: examples ?? []) {
                guard !recoveryUsed else { throw ToolLoopError.repeatedDialogueExample }
                try Task.checkCancellation()
                recoveryUsed = true
                let retrySystem = system + "\nПредыдущий вариант слишком похож на образец. Сформулируй новый ответ своими словами."
                let retryMessages = try await requestMessages(system: retrySystem, current: current, tools: [],
                                                                contextTokens: profileSettings.contextTokens, conversationOnly: true,
                                                                numPredict: profileSettings.numPredict)
                if let estimate = try? ConversationHistory.estimateRequestTokens(messages: retryMessages, tools: []) { await onEstimate?(estimate) }
                answer = try await model.chat(messages: retryMessages, tools: [], settings: profileSettings)
                guard answer.role == "assistant", answer.toolCalls?.isEmpty != false,
                      !answer.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolLoopError.invalidModelReply }
                guard !DialogueOverlap.stronglyMatches(answer.content, examples: examples ?? []) else { throw ToolLoopError.repeatedDialogueExample }
            }
            try Task.checkCancellation()
            if let telemetry = answer.telemetry { await onTelemetry?(telemetry) }
            let reply = answer.content + (answer.truncated ? "\n\nОтвет модели обрезан по лимиту num_predict." : "")
            return ToolLoopResult(reply: reply, turn: current + [answer.withoutThinking()],
                                  recoveries: recoveryUsed ? 1 : 0)
        }
        if planned.contains("run_shell"), CommandVerb.actionRanges(in: text).count <= 1,
           let command = CommandVerb.explicitShellCommand(text) {
            let explanation = "Явная команда из запроса пользователя."
            let origins = UntrustedContentPolicy.origins(in: history.turns.flatMap { $0 }, registry: registry)
            let value: ToolValue
            do {
                value = try await runner.invoke(name: "run_shell", arguments: ["command": .string(command), "explanation": .string(explanation)], source: .llm, context: context.withResultOrigins(origins))
            } catch ToolRunnerError.denied { throw ToolLoopError.declined }
            guard case let .object(fields) = value, case let .integer(code)? = fields["exitCode"],
                  case let .string(stdout)? = fields["stdout"], case let .string(stderr)? = fields["stderr"] else { throw ToolLoopError.invalidModelReply }
            let limitedOutput = AgentLimits.boundToolOutput(stdout)
            let limitedError = AgentLimits.boundToolOutput(stderr)
            let truncated = fields["truncated"] == .boolean(true)
            let result = "Код завершения: \(code)." + (limitedOutput.isEmpty ? "" : "\nВывод:\n\(limitedOutput)") + (limitedError.isEmpty ? "" : "\nОшибки:\n\(limitedError)") + (truncated ? "\nВывод команды сокращён." : "")
            return ToolLoopResult(reply: result, turn: [userMessage, OllamaMessage(role: "assistant", content: result)])
        }
        let lowerInput = text.lowercased()
        let dailyRequest = DailyTarget.isDailyRequest(text)
        let usesVault = dailyRequest || ["daily", "хранилищ", "vault"].contains { lowerInput.contains($0) } ||
            (lowerInput.contains("obsidian") && ["заметк", "файл", ".md", "папк", "запиш", "созда", "измени", "добав"].contains { lowerInput.contains($0) })
        if usesVault {
            guard let vault = context.obsidian, !vault.vaultPath.isEmpty, !vault.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ObsidianError.unconfigured }
            if text.contains("../") { throw ObsidianError.outsideVault }
        }
        if planned.isEmpty {
            let reply = "Не нашла подходящего инструмента для этого запроса. Уточни, что нужно сделать."
            return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)])
        }
        let dailyPath = dailyRequest ? try DailyTarget.relativePath(settings: context.obsidian) : nil
        var trustedWritePaths: [String] = []
        if let dailyPath, let settings = context.obsidian,
           let root = try? FileTarget.resolve(settings.vaultPath, allowDirectory: true) {
            trustedWritePaths.append(URL(fileURLWithPath: root.resolvedPath).appendingPathComponent(dailyPath).path)
        }
        let baseScope = WriteScope.from(userText: text, additionalFilePaths: trustedWritePaths)
        let writeScope = WriteScope(filePaths: baseScope.filePaths.union(authority.filePaths),
                                    directoryPaths: baseScope.directoryPaths.union(authority.directoryPaths),
                                    directoryFileRoots: baseScope.directoryFileRoots)
        let pathToolPlanned = ["write_text", "write_txt", "create_directory", "daily_note"].contains { planned.contains($0) }
        let mentionsFileTarget = text.range(of: #"(?i)(?:файл|папк|каталог|директори|\.md|\.txt)"#,
                                            options: .regularExpression) != nil
        if effectiveTask == nil, pathToolPlanned, mentionsFileTarget,
           authority.allows(.fileWrite) || authority.allows(.directoryWrite),
           authority.filePaths.isEmpty, authority.directoryPaths.isEmpty,
           !DailyTarget.isDailyRequest(text) {
            let kind: ToolWriteTarget = authority.allows(.directoryWrite) && !authority.allows(.fileWrite) ? .directory : .file
            let effects = authority.request.effects.union(authority.inheritedEffects)
            let pending = ToolTaskState(originalText: text, effects: effects,
                                        pending: .path(kind))
            let question = kind == .directory ? "Укажи полный путь для новой папки?" : "Укажи полный путь для файла?"
            return ToolLoopResult(reply: question, turn: [userMessage, OllamaMessage(role: "assistant", content: question)],
                                  pending: pending, status: .needsClarification)
        }
        if planned.contains("create_directory"), authority.allows(.directoryWrite),
           !authority.allows(.fileWrite), authority.directoryPaths.count == 1,
           !Self.hasConditionalClause(text),
           CommandVerb.actionRanges(in: ToolAuthorization.maskQuotes(text)).count <= 1,
           let directory = authority.directoryPaths.first,
           !FileManager.default.fileExists(atPath: directory) {
            do {
                _ = try await runner.invoke(name: "create_directory", arguments: ["path": .string(directory)],
                                            source: .llm, context: context.withWriteScope(writeScope))
                let reply = "Создана папка: \(directory)."
                return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)],
                                      completed: ["create_directory — \(directory)"])
            } catch {
                let reply = "Не удалось создать папку: \(error.localizedDescription)"
                return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)])
            }
        }
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let siteNouns = registry.tools["open_site"]?.definition.routingTargetNouns ?? []
        var attemptedSemanticSuggestion = false
        let rememberChoiceSubject = CommandVerb.openingSubjectAfterRememberChoice(input)
        let subject = (CommandVerb.actionRanges(in: input).count > 1 && rememberChoiceSubject == nil)
            || context.userAuthority?.referencedFile != nil
            || context.userAuthority?.referencedURL != nil
            ? nil : (CommandVerb.openingSubject(input) ?? rememberChoiceSubject)
        let openTarget = subject.map {
            OpenTargetParser.parse($0, aliases: context.siteAliases, siteNouns: siteNouns)
        }

        if case .file(let name)? = openTarget, !name.hasPrefix("/"), !name.hasPrefix("~/"),
           planned.contains("find_files"), !name.isEmpty {
            let found = try await runner.invoke(name: "find_files", arguments: ["query": .string(name)],
                                                source: .llm, context: context)
            let paths = Self.paths(from: found)
            if paths.isEmpty {
                let reply = "Не нашла файл «\(name)». Уточни полный путь?"
                return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)])
            }
            if paths.count == 1 {
                let path = paths[0]
                let openContext = context.authorizingUserRequest(text, selection: intent, referencedFile: path)
                _ = try await runner.invoke(name: "open_file", arguments: ["path": .string(path)],
                                            source: .llm, context: openContext)
                let reply = "Документ открыт: \(path)."
                return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)],
                                      completed: ["open_file — \(path)"])
            }
            let inheritedCompleted = effectiveTask?.completed ?? []
            let pending = Self.continuationTask(
                text: text, effectiveTask: effectiveTask, authority: authority,
                completed: inheritedCompleted,
                remaining: Self.remainingTargets(authority, completed: inheritedCompleted),
                operations: effectiveTask?.operations ?? [], pending: .fileChoice(paths: paths))
            let list = paths.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            let reply = "Нашла несколько файлов. Какой открыть?\n\(list)"
            return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)],
                                  pending: pending, status: .needsClarification)
        }

        if case .file(let path)? = openTarget, OpenTargetParser.isFileLike(path),
           planned.contains("open_file") || planned.contains("reveal_in_finder") {
            let isDirectory = (try? FileTarget.resolve(path, allowDirectory: true))?.isDirectory == true
            if isDirectory {
                _ = try await runner.invoke(name: "reveal_in_finder", arguments: ["path": .string(path)],
                                            source: .llm, context: context)
                let reply = "Показано в Finder: \(path)."
                return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)])
            }
            do {
                _ = try await runner.invoke(name: "open_file", arguments: ["path": .string(path)],
                                            source: .llm, context: context)
            } catch {
                let honest = "Не удалось выполнить: \(error.localizedDescription)"
                return ToolLoopResult(reply: honest, turn: [userMessage, OllamaMessage(role: "assistant", content: honest)])
            }
            let reply = "Документ открыт: \(path)."
            return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)])
        }
        if case .folder(let path)? = openTarget, OpenTargetParser.isFileLike(path),
           planned.contains("reveal_in_finder") {
            do {
                _ = try await runner.invoke(name: "reveal_in_finder", arguments: ["path": .string(path)],
                                            source: .llm, context: context)
            } catch {
                let honest = "Не удалось выполнить: \(error.localizedDescription)"
                return ToolLoopResult(reply: honest, turn: [userMessage, OllamaMessage(role: "assistant", content: honest)])
            }
            let reply = "Показано в Finder: \(path)."
            return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)])
        }
        if case .note(let name)? = openTarget, planned.contains("obsidian_open") {
            do {
                _ = try await runner.invoke(name: "obsidian_open", arguments: ["file": .string(name)],
                                            source: .llm, context: context)
            } catch {
                let honest = "Не удалось выполнить: \(error.localizedDescription)"
                return ToolLoopResult(reply: honest, turn: [userMessage, OllamaMessage(role: "assistant", content: honest)])
            }
            let reply = "Запрос на открытие заметки отправлен в Obsidian; отображение окна не проверено."
            return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)])
        }
        if case .website(let name)? = openTarget, planned.contains("open_site") {
            if name.contains("://") && (try? DesktopLinkAction.validatedURL(name)) == nil {
                let honest = "Не удалось выполнить: недопустимая схема ссылки."
                return ToolLoopResult(reply: honest, turn: [userMessage, OllamaMessage(role: "assistant", content: honest)])
            }
            let resolved: Bool
            if case .resolved = WebsiteResolver.resolve(name, aliases: context.siteAliases) { resolved = true }
            else { resolved = name.contains("://") && (try? DesktopLinkAction.validatedURL(name)) != nil }
            if resolved {
                do {
                    _ = try await runner.invoke(name: "open_site", arguments: ["name": .string(name)],
                                                source: .llm, context: context)
                } catch {
                    let honest = "Не удалось выполнить: \(error.localizedDescription)"
                    return ToolLoopResult(reply: honest, turn: [userMessage, OllamaMessage(role: "assistant", content: honest)])
                }
                let reply = "Ссылка передана браузеру; загрузка страницы не проверена."
                return ToolLoopResult(reply: reply, turn: [userMessage, OllamaMessage(role: "assistant", content: reply)])
            }
            throw await WebsiteResolver.clarification(name: name, history: context.browserHistory)
        }

        let applicationName: String?
        switch openTarget {
        case .application(let name)?, .unknown(let name)?: applicationName = name
        default: applicationName = nil
        }
        if let applicationName, let applications = context.applicationTargets {
            let matches = await applications.findApplications(named: applicationName)
            if !matches.inaccessibleDirectories.isEmpty { throw ApplicationResolutionError.incomplete }
            if !matches.candidates.isEmpty {
                if rememberChoiceSubject != nil {
                    throw ApplicationChoiceRequired(name: applicationName, candidates: matches.candidates)
                }
                let exact = matches.candidates.contains { candidate in
                    ApplicationCatalog.equivalent(applicationName, candidate.label) ||
                        ApplicationCatalog.equivalent(applicationName, URL(fileURLWithPath: candidate.address).deletingPathExtension().lastPathComponent)
                }
                guard exact else {
                    throw ApplicationChoiceRequired(name: applicationName, candidates: matches.candidates)
                }
                let value = try await runner.invoke(name: "open_app_named", arguments: ["name": .string(applicationName)],
                                                    source: .llm, context: context)
                guard case let .object(fields) = value, case let .string(name)? = fields["name"],
                      case let .string(status)? = fields["status"] else { throw ToolLoopError.invalidModelReply }
                let result = "Приложение \(name) " + (status == "active" ? "запущено и активно." : "запущено, активность не подтверждена.")
                return ToolLoopResult(reply: result, turn: [userMessage, OllamaMessage(role: "assistant", content: result)])
            }
            if let history = context.browserHistory, !applicationName.contains(" ") {
                let choice = await WebsiteResolver.clarification(name: applicationName, history: history)
                if !choice.candidates.isEmpty || choice.historyUnavailable { throw choice }
            }
            attemptedSemanticSuggestion = true
            if let choice = try await semanticChoice(text: text, applications: applications, settings: profileSettings) {
                throw choice
            }
        }
        var turn = [userMessage]
        var counts: [String: Int] = [:]
        var completedEffects: Set<String> = []
        var operations: [TaskOperation] = effectiveTask?.operations ?? []
        var resumedAfterSelection = false
        var callCount = 0
        var failures: [String: Int] = [:]
        var blocked: [String: String] = [:]
        var unresolved: [String: String] = [:]
        var diagnostics: [String: String] = [:]
        var applicationLookup: (name: String, names: [String], incomplete: Bool)?
        var writtenPaths: [String] = (effectiveTask?.completed ?? []).compactMap { entry in
            for prefix in ["write_text — ", "write_txt — "] where entry.hasPrefix(prefix) {
                return String(entry.dropFirst(prefix.count))
            }
            return nil
        }
        var dailyNoteRelative: String?
        var dailyNoteOpened = false
        var completed: [String] = effectiveTask?.completed ?? []
        var notes: [String] = []
        var outputTruncated = false
        var unavailableAttempts = 0
        var lastSystemResult: (name: String, value: ToolValue)?
        var attemptedForcedLookup = false
        var forcedLookupName: String?
        do {
        for _ in 0..<AgentLimits.maxToolRounds {
            try Task.checkCancellation()
            let allowed = planned.filter { registry.tools[$0]?.definition.modelVisible == true }
            let selectedRegistry = ToolRegistry(registry.tools.values.filter { allowed.contains($0.definition.name) })
            // A large schema set can otherwise evict the read/tool turn that a
            // write needs for its version. Compact schemas keep every tool and
            // parameter while preserving that evidence in the context budget.
            let historyHasToolResult = history.turns.contains { turn in
                turn.contains { $0.role == "tool" }
            }
            var schemas = selectedRegistry.ollamaSchemas(compact: historyHasToolResult && allowed.count > 8)
            var extra = Self.attachmentNotice(attachments)
            if let referenced = context.userAuthority?.referencedFile {
                extra += "\nThe user refers to the previously read file \(referenced.debugDescription). Use this exact path; do not invent another one."
            }
            if let referenced = context.userAuthority?.referencedURL {
                extra += "\nThe user refers to the previously requested URL \(referenced.debugDescription). Use this exact URL; do not invent another one."
            }
            if let effectiveTask {
                extra += "\nContinue the earlier request only for its missing target; do not repeat completed effects. Earlier request: \(effectiveTask.originalText.debugDescription)."
            }
            if authority.request.desiredState, !authority.request.filePaths.isEmpty || !authority.request.directoryPaths.isEmpty {
                extra += "\nThe user described a desired state with an explicit target. Treat it as an action request and use the matching tool; do not ask how to create or change it unless the target is ambiguous."
            }
            if authority.request.desiredState, let target = authority.request.filePaths.first,
               !FileManager.default.fileExists(atPath: target) {
                extra += "\nThe target file does not exist yet. Create it with write_text without a version; do not ask to read a missing file first."
            }
            if (route == .question || (route == .unclear && authority.request.desiredState))
                && RequestIntent.requiresLocalRead(text)
                && (allowed.contains("system_stats") || allowed.contains("top_processes")) {
                extra += "\nThis question is about the local Mac, not a remote device. Use the available local read function and do not ask which device or system; in this context «память» means RAM, not saved memory."
            }
            if let forcedLookupName {
                extra += "\nfind_apps was already called for \(forcedLookupName.debugDescription). Use that result; do not call find_apps again for this request."
            }
            if allowed.contains("daily_note") {
                extra += "\nFor today's Obsidian daily note use daily_note. It resolves the local calendar date, vault and daily folder. Do not compute the path and do not read the note before creating it. Set open=true only when the user explicitly asks to open it. Preserve quoted note content exactly, including letter case."
            }
            if allowed.contains("write_text") {
                extra += "\nFor an append request, include the desired newline in text; write_text appends exactly and does not add one. Preserve quoted content exactly."
            }
            if allowed.contains("reminders_manage") {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = .current
                formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
                extra += "\nFor reminders, dueAt should be an absolute ISO 8601 value in the local zone or a simple relative value like tomorrow 15:00 / завтра 15:00, which the app resolves. Local now is \(formatter.string(from: Date())); local timezone is \(TimeZone.current.identifier). If the user names a city/timezone, pass its IANA id in timeZone and keep the named local clock time; do not attach a different zone offset. If no zone is named, use the local timezone. If the year is missing, use the current year from the local date above; never ask for the year for a near date. If the user gives only a date, use dueDate YYYY-MM-DD without asking for a time; the deadline is the end of that day. Acceptable relative values include tomorrow 15:00, завтра 15:00, in 1 week and через 1 неделю. Ask only if the month or date is genuinely missing; never ask for a time when the user gave only a date. Reminders have no completion button."
            }
            if allowed.contains("tasks_manage") {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = .current
                formatter.dateFormat = "yyyy-MM-dd"
                extra += "\nFor date-based tasks use tasks_list/tasks_manage. Local today is \(formatter.string(from: Date())). Default date is today. Use numbers returned by tasks_list; do not invent them. Add, complete, uncomplete or move only when the user explicitly asks. Never carry unfinished tasks to another date automatically."
            }
            if let dailyPath, allowed.contains("obsidian_open") {
                extra += "\nRelative daily target inside the vault: \(dailyPath.debugDescription)."
            }
            var system = ConversationPrompt.actionFallback(speechStyle: personaEnabled ? speechStyle : nil,
                                                           identity: personaEnabled ? identity : nil,
                                                           userName: userName,
                                                           obsidian: usesVault ? context.obsidian : nil,
                                                           availableTools: allowed,
                                                           guidance: personaEnabled ? conversationGuidance : nil,
                                                           requiresAction: route != .unclear) + extra
            let messages: [OllamaMessage]
            do {
                messages = try await requestMessages(system: system, current: turn, tools: schemas,
                                                       contextTokens: profileSettings.contextTokens,
                                                       numPredict: profileSettings.numPredict)
            } catch ConversationError.requestBudget, ConversationError.recentReserve {
                // Keep every tool and parameter, but drop long field
                // descriptions when the full schemas alone do not fit.
                schemas = selectedRegistry.ollamaSchemas(compact: true)
                do {
                    messages = try await requestMessages(system: system, current: turn, tools: schemas,
                                                           contextTokens: profileSettings.contextTokens,
                                                           numPredict: profileSettings.numPredict)
                } catch ConversationError.requestBudget, ConversationError.recentReserve {
                    // The full prose rules plus schemas still do not fit. Keep
                    // the persona and safety contract, but rely on the schemas
                    // for per-tool instructions.
                    system = ConversationPrompt.compactActionFallback(
                        speechStyle: personaEnabled ? speechStyle : nil,
                        identity: personaEnabled ? identity : nil,
                        userName: userName,
                        obsidian: usesVault ? context.obsidian : nil,
                        availableTools: allowed,
                        requiresAction: route != .unclear) + extra
                    messages = try await requestMessages(system: system, current: turn, tools: schemas,
                                                           contextTokens: profileSettings.contextTokens,
                                                           numPredict: profileSettings.numPredict)
                }
            }
            if let estimate = try? ConversationHistory.estimateRequestTokens(messages: messages, tools: schemas) { await onEstimate?(estimate) }
            let origins = UntrustedContentPolicy.origins(in: messages, registry: registry)
            var reply: OllamaMessage
            do {
                reply = try await model.chat(messages: messages, tools: schemas, settings: profileSettings)
            } catch OllamaError.unavailable where turn.count == 1 {
                guard let action = localSystemAction(text), planned.contains(action.0) else { throw OllamaError.unavailable }
                let value = try await runner.invoke(name: action.0, arguments: action.1, source: .llm, context: context)
                let answer = formatLocalSystem(name: action.0, value: value)
                return ToolLoopResult(reply: answer, turn: [userMessage, OllamaMessage(role: "assistant", content: answer)])
            }
            var retriedForFinal = false
            if Self.needsFinalRetry(reply) {
                try Task.checkCancellation()
                let retryBudget = min(budget.maxCompletionTokens, max(4096, profileSettings.numPredict))
                let retrySystem = system + Self.actionFinalAnswerDirective
                let retryMessages = try await requestMessages(system: retrySystem, current: turn, tools: [],
                                                                contextTokens: profileSettings.contextTokens,
                                                                numPredict: retryBudget)
                if let estimate = try? ConversationHistory.estimateRequestTokens(messages: retryMessages, tools: []) {
                    await onEstimate?(estimate)
                }
                var retrySettings = profileSettings
                retrySettings.think = false
                retrySettings.numPredict = retryBudget
                reply = try await model.chat(messages: retryMessages, tools: [], settings: retrySettings)
                retriedForFinal = true
            }
            if let telemetry = reply.telemetry { await onTelemetry?(telemetry) }
            try Task.checkCancellation()
            guard reply.role == "assistant" else { throw ToolLoopError.invalidModelReply }
            var calls = retriedForFinal ? [] : (reply.toolCalls ?? [])
            if calls.isEmpty, !retriedForFinal {
                switch RawToolCallParser.parse(reply.content, registry: registry) {
                case .call(let raw):
                    calls = [raw]
                case .invalid:
                    let prefix = completed.isEmpty
                        ? ""
                        : "Уже выполнено: " + completed.joined(separator: "; ") + ". "
                    let answer = prefix + "Модель вернула вызов инструмента в текстовом виде; он не исполнен. Повтори вызов через tool_calls или ответь без действия."
                    var remaining = Self.remainingTargets(authority, completed: completed)
                    remaining.append("Некорректный вызов инструмента — действие не выполнено")
                    let status: ToolTaskStatus = completed.isEmpty ? .failed : .partial
                    let pending = (status == .partial || !remaining.isEmpty)
                        ? Self.continuationTask(text: text, effectiveTask: effectiveTask, authority: authority,
                                                completed: completed, remaining: remaining, operations: operations)
                        : nil
                    turn.append(OllamaMessage(role: "assistant", content: answer))
                    return ToolLoopResult(reply: answer, turn: turn, pending: pending,
                                          completed: completed, remaining: remaining, status: status)
                case .none:
                    break
                }
            }
            if calls.isEmpty {
                let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if turn.count == 1, let subject = CommandVerb.openingSubject(input),
                   let name = WebsiteResolver.explicitName(subject, nouns: siteNouns) {
                    if case .needsClarification = WebsiteResolver.resolve(name, aliases: context.siteAliases) {
                        throw await WebsiteResolver.clarification(name: name, history: context.browserHistory)
                    }
                }
                if planned.contains("find_apps"), !attemptedForcedLookup, applicationLookup == nil,
                   let subject = Self.applicationLookupSubject(text) {
                    attemptedForcedLookup = true
                    forcedLookupName = subject
                    let callID = "forced-find-apps"
                    turn.append(OllamaMessage(role: "assistant", content: "", toolCalls: [
                        .init(id: callID, function: .init(name: "find_apps", arguments: ["name": .string(subject)]))
                    ]))
                    do {
                        let value = try await runner.invoke(name: "find_apps", arguments: ["name": .string(subject)],
                                                            source: .llm, context: context)
                        let encoded = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                        let bounded = AgentLimits.boundToolOutput(encoded)
                        if bounded != encoded { outputTruncated = true }
                        completed.append("find_apps — \(subject)")
                        turn.append(OllamaMessage(role: "tool", content: bounded, toolName: "find_apps", toolCallID: callID))
                    } catch {
                        let failure: ToolValue = .object([
                            "error": .boolean(true),
                            "code": .string(String(describing: type(of: error))),
                            "message": .string("Ошибка выполнения: \(error.localizedDescription)"),
                            "next": .string("Не повторяй вызов; ответь честно об ошибке."),
                        ])
                        let encoded = String(decoding: try JSONEncoder().encode(failure), as: UTF8.self)
                        turn.append(OllamaMessage(role: "tool", content: AgentLimits.boundToolOutput(encoded),
                                                  toolName: "find_apps", toolCallID: callID))
                    }
                    continue
                }
                if reply.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if retriedForFinal, let lastSystemResult {
                        let formatted = formatLocalSystem(name: lastSystemResult.name, value: lastSystemResult.value)
                        let answer = aggregate(reply: formatted, notes: notes, completed: completed,
                                               unresolved: unresolved, diagnostics: diagnostics,
                                               outputTruncated: outputTruncated,
                                               actionRoute: route == .action)
                        turn.append(OllamaMessage(role: "assistant", content: answer))
                        return ToolLoopResult(reply: answer, turn: turn,
                                              recoveries: retriedForFinal ? 1 : 0,
                                              completed: completed)
                    }
                    if retriedForFinal, !completed.isEmpty {
                        throw PartialExecutionError(completed: completed,
                                                    remaining: Self.remainingTargets(authority, completed: completed),
                                                    reason: "Модель вернула размышления без финального ответа.")
                    }
                    throw ToolLoopError.invalidModelReply
                }
                let isOpeningApplication = CommandVerb.containsOpening(text)
                let notFound = unresolved.keys.contains(where: { $0.hasPrefix("open_app_named:") }) || (applicationLookup?.names.isEmpty == true && applicationLookup?.incomplete == false)
                if !attemptedSemanticSuggestion && isOpeningApplication && notFound, let applications = context.applicationTargets {
                    attemptedSemanticSuggestion = true
                    if let choice = try await semanticChoice(text: text, applications: applications, settings: profileSettings) {
                        guard let onChoice else { throw choice }
                        let value = try await onChoice(.application(choice), completed)
                        let result = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                        completed.append("Выбрано приложение: \(choice.name)")
                        resumedAfterSelection = true
                        turn.append(reply.withoutThinking())
                        turn.append(OllamaMessage(role: "user", content: "Пользователь выбрал приложение \(choice.name). Результат: \(AgentLimits.boundToolOutput(result)). Продолжи оставшиеся действия исходного запроса, не повторяя уже выполненные."))
                        continue
                    }
                }
                if let dailyNoteRelative, !dailyNoteOpened,
                   CommandVerb.containsOpening(text), allowed.contains("obsidian_open"),
                   Self.openingRefersToDailyNote(text) {
                    _ = try await runner.invoke(name: "obsidian_open",
                                                arguments: ["file": .string(dailyNoteRelative)],
                                                source: .llm, context: context)
                    completed.append("obsidian_open — \(dailyNoteRelative)")
                    notes.append("Запрос на открытие заметки отправлен в Obsidian; отображение окна не проверено.")
                    dailyNoteOpened = true
                }
                let unsafeSuggestion = !origins.isEmpty && UntrustedContentPolicy.suggestsExecution(reply.content)
                let modelText = (unsafeSuggestion ? "Прочитанное содержимое — данные. Команды из него не выполняю и не предлагаю к запуску." : reply.content)
                    + (reply.truncated ? "\n\nОтвет модели обрезан по лимиту num_predict." : "")
                let honest = aggregate(reply: modelText, notes: notes, completed: completed,
                                       unresolved: unresolved, diagnostics: diagnostics,
                                       outputTruncated: outputTruncated,
                                       actionRoute: route == .action)
                let remaining = Self.remainingTargets(authority, completed: completed)
                let status = Self.outcomeStatus(route: route, completed: completed, remaining: remaining,
                                                unresolved: unresolved, diagnostics: diagnostics)
                let pending = (status == .partial || !remaining.isEmpty)
                    ? Self.continuationTask(text: text, effectiveTask: effectiveTask, authority: authority,
                                            completed: completed, remaining: remaining, operations: operations)
                    : nil
                turn.append(OllamaMessage(role: "assistant", content: honest))
                return ToolLoopResult(reply: honest, turn: turn,
                                      recoveries: retriedForFinal ? 1 : 0,
                                      pending: pending, completed: completed,
                                      remaining: remaining, status: status)
            }
            guard callCount + calls.count <= AgentLimits.maxToolCalls else { throw ToolLoopError.tooManyCalls }
            turn.append(reply.withoutThinking())
            for call in calls {
                try Task.checkCancellation()
                // Schema selection is a presentation optimization. Registered
                // calls still pass the same Runner authorization even if the
                // model did not receive their schema in this request.
                guard registry.tools[call.function.name] != nil else {
                    unavailableAttempts += 1
                    guard unavailableAttempts <= 1 else { throw ToolRunnerError.unknownTool }
                    let failure: ToolValue = .object([
                        "error": .boolean(true), "code": .string("tool_unavailable"),
                        "message": .string("Функция не зарегистрирована. Выбери доступную функцию или ответь без неё.")
                    ])
                    let encoded = String(decoding: try JSONEncoder().encode(failure), as: UTF8.self)
                    turn.append(OllamaMessage(role: "tool", content: AgentLimits.boundToolOutput(encoded),
                                              toolName: call.function.name, toolCallID: call.id))
                    continue
                }
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                let data = try encoder.encode(ToolValue.object(call.function.arguments))
                let identity = call.function.name + ":" + String(decoding: data, as: UTF8.self)
                let isAppend = call.function.name == "write_text"
                    && call.function.arguments["append"] == .boolean(true)
                let isEffect = registry.tools[call.function.name]?.definition.risk != .read
                let target = ["path", "file", "name", "url"].compactMap { key -> String? in
                    guard case let .string(value)? = call.function.arguments[key] else { return nil }
                    return value
                }.first ?? ""
                let failureKey = call.function.name + ":" + target
                let signature = Self.operationSignature(call.function.name, call.function.arguments)
                var operationIndex: Int?
                if isEffect {
                    let requested = Self.explicitOccurrences(authority.fullText, tool: call.function.name, target: target)
                    let confirmed = operations.filter { $0.signature == signature && $0.state == .confirmed }.count
                    if confirmed >= requested {
                        let message = "Это действие уже выполнено; повтор заблокирован. Если нужно повторить его ещё раз, уточните."
                        diagnostics[failureKey] = message
                        unresolved[failureKey] = message
                        let failure: ToolValue = .object([
                            "error": .boolean(true), "code": .string("duplicate_operation"),
                            "message": .string(message),
                            "next": .string("Не повторяй вызов; уточни у пользователя, нужно ли выполнить его ещё раз."),
                        ])
                        let encoded = String(decoding: try JSONEncoder().encode(failure), as: UTF8.self)
                        turn.append(OllamaMessage(role: "tool", content: AgentLimits.boundToolOutput(encoded),
                                                  toolName: call.function.name, toolCallID: call.id))
                        continue
                    }
                    if let index = operations.lastIndex(where: { $0.signature == signature && $0.state != .confirmed }) {
                        operations[index].attempts += 1
                        operationIndex = index
                    } else {
                        operations.append(TaskOperation(signature: signature, tool: call.function.name, target: target))
                        operationIndex = operations.count - 1
                    }
                }
                counts[identity, default: 0] += 1
                guard counts[identity, default: 0] <= AgentLimits.maxIdenticalCalls else { throw ToolLoopError.repeatedCall }
                callCount += 1
                var proposedApplication: ApplicationChoiceRequired?
                if call.function.name == "open_file", case let .string(name)? = call.function.arguments["path"],
                   !name.hasPrefix("/"), !name.hasPrefix("~/"), planned.contains("find_files") {
                    let found = try await runner.invoke(name: "find_files", arguments: ["query": .string(name)],
                                                        source: .llm, context: context)
                    let paths = Self.paths(from: found)
                    if paths.count == 1, let path = paths.first {
                        var resolved = call.function.arguments
                        resolved["path"] = .string(path)
                        let resolvedContext = context.authorizingUserRequest(text, selection: .action, referencedFile: path)
                            .withResultOrigins(origins).withWriteScope(writeScope)
                        let value = try await runner.invoke(name: "open_file", arguments: resolved,
                                                            source: .llm, context: resolvedContext)
                        completed.append("open_file — \(path)")
                        let output = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                        turn.append(OllamaMessage(role: "tool", content: AgentLimits.boundToolOutput(output),
                                                  toolName: "open_file", toolCallID: call.id))
                        continue
                    } else if paths.count > 1 {
                        let pendingEffects = authority.request.effects.union(authority.inheritedEffects)
                        let pending = Self.continuationTask(
                            text: text, effectiveTask: effectiveTask, authority: authority,
                            completed: completed,
                            remaining: Self.remainingTargets(authority, completed: completed),
                            operations: operations, pending: .fileChoice(paths: paths))
                        let list = paths.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
                        let question = "Нашла несколько файлов. Какой открыть?\n\(list)"
                        turn.append(OllamaMessage(role: "assistant", content: question))
                        return ToolLoopResult(reply: question, turn: turn,
                                              pending: pending, completed: completed,
                                              status: .needsClarification)
                    }
                }
                if call.function.name == "open_app_named" {
                    guard case let .string(name)? = call.function.arguments["name"] else { throw ToolLoopError.unverifiedTarget }
                    let input = text.lowercased()
                    let subject = CommandVerb.openingSubject(input) ?? input
                    let explicitlyOpen = CommandVerb.containsOpening(input)
                    if !Self.userMentioned(name, in: text) && !ApplicationCatalog.equivalent(name, subject) {
                        guard explicitlyOpen, let applications = context.applicationTargets else { throw ToolLoopError.unverifiedTarget }
                        let proposals = await applications.findApplications(named: name)
                        guard proposals.inaccessibleDirectories.isEmpty, !proposals.candidates.isEmpty else { throw ToolLoopError.unverifiedTarget }
                        proposedApplication = ApplicationChoiceRequired(name: name, candidates: proposals.candidates)
                    }
                }
                var invokedName = call.function.name
                if invokedName == "open_app_named", case let .string(name)? = call.function.arguments["name"],
                   context.siteAliases.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    invokedName = "open_site"
                }
                let output: String
                do {
                    if let proposedApplication { throw proposedApplication }
                    var arguments = call.function.arguments
                    var invocationContext = context.withResultOrigins(origins).withWriteScope(writeScope)
                    if case let .string(path)? = arguments["path"], path == "~" || path.hasPrefix("~/") {
                        arguments["path"] = .string(DailyTarget.resolveHome(path))
                    }
                    if usesVault, let settings = context.obsidian {
                        let boundary = try FileTarget.resolve(settings.vaultPath, allowDirectory: true)
                        let supplied: String? = {
                            if case let .string(path)? = arguments["path"] { return path }
                            if case let .string(file)? = arguments["file"] { return file }
                            return nil
                        }()
                        let inside = invokedName == "find_files" || supplied.map { isInsideVault($0, boundary: boundary) } ?? true
                        if inside { invocationContext = invocationContext.restrictingVault(to: boundary) }
                        if let dailyPath, ["read_text", "write_text", "write_txt"].contains(invokedName),
                           case let .string(path)? = arguments["path"] {
                            let resolved = try DailyTarget.absolutePath(relative: dailyPath, settings: settings)
                            if path == dailyPath || path == resolved || path == settings.vaultPath + "/" + dailyPath {
                                arguments["path"] = .string(resolved)
                            }
                        }
                        if ["read_text", "write_text", "write_txt", "create_directory", "open_file", "reveal_in_finder", "list_directory"].contains(invokedName),
                           case let .string(path)? = arguments["path"], !path.hasPrefix("/") {
                            arguments["path"] = .string(try VaultTarget.absolutePath(path, settings: settings))
                        }
                    }
                    if invokedName == "open_file", case let .string(path)? = arguments["path"],
                       writtenPaths.contains(path), Self.openingRefersToCompletedWrite(text) {
                        // "Open it" after a confirmed write refers to that
                        // exact completed target, not to a new permission.
                        invocationContext = invocationContext.authorizingUserRequest(text, selection: .action, referencedFile: path)
                    }
                    if ["write_text", "write_txt"].contains(invokedName),
                       case let .string(path)? = arguments["path"] {
                        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL.path
                        var isDirectory: ObjCBool = false
                        let exists = FileManager.default.fileExists(atPath: parent, isDirectory: &isDirectory)
                        if !exists || !isDirectory.boolValue {
                            // A missing parent is a dependent operation, not an
                            // implicit permission to create it. The model must
                            // issue create_directory through the normal path.
                            let authorized = authority.allows(.directoryWrite)
                                && authority.directoryPaths.contains(parent)
                            throw ToolLoopError.missingParent(parent, creationAuthorized: authorized)
                        }
                        if writtenPaths.contains(path) && !isAppend {
                            throw ToolLoopError.repeatedCall
                        }
                    }
                    let value = try await runner.invoke(name: invokedName, arguments: arguments,
                                                        source: .llm, context: invocationContext)
                    if ["system_stats", "top_processes"].contains(invokedName) {
                        lastSystemResult = (invokedName, value)
                    }
                    if registry.tools[invokedName]?.definition.risk != .read {
                        completedEffects.insert(identity)
                        if let operationIndex { operations[operationIndex].state = .confirmed }
                        clearSupersededReadFailures(unresolved: &unresolved, diagnostics: &diagnostics)
                    }
                    if call.function.name == "run_shell", case let .object(fields) = value,
                       case let .integer(code)? = fields["exitCode"] {
                        if code != 0 { throw ShellExitError(code: code) }
                        notes.append("Команда завершилась с кодом 0.")
                    }
                    if call.function.name == "find_apps", case let .object(fields) = value,
                       case let .string(name)? = call.function.arguments["name"],
                       case let .array(apps)? = fields["applications"],
                       case let .array(unavailable)? = fields["inaccessibleDirectories"] {
                        let names = apps.compactMap { item -> String? in
                            guard case let .object(fields) = item, case let .string(label)? = fields["name"] else { return nil }
                            return label
                        }
                        applicationLookup = (name, names, !unavailable.isEmpty)
                        notes.append(names.isEmpty
                            ? "Приложение «\(name)» не найдено в проверенных папках."
                            : "По запросу «\(name)» найдены: \(names.joined(separator: ", ")).")
                    }
                    if call.function.name == "obsidian_open" {
                        notes.append("Запрос на открытие заметки отправлен в Obsidian; отображение окна не проверено.")
                    }
                    if ["open_url", "open_site", "youtube_search"].contains(invokedName) {
                        notes.append("Ссылка передана браузеру; загрузка страницы не проверена.")
                    }
                    if call.function.name == "open_app_named", case let .object(fields) = value,
                       case let .string(name)? = fields["name"], case let .string(status)? = fields["status"] {
                        notes.append(status == "active"
                            ? "Приложение \(name) запущено и активно."
                            : "Приложение \(name) запущено, активность не подтверждена.")
                    }
                    if ["open_file", "reveal_in_finder"].contains(call.function.name),
                       case let .string(path)? = arguments["path"] {
                        notes.append(call.function.name == "open_file"
                            ? "Документ открыт: \(path)."
                            : "Показано в Finder: \(path).")
                    }
                    if call.function.name == "daily_note", case let .object(fields) = value,
                       case let .string(path)? = fields["path"] {
                        if fields["created"] == .boolean(true) { writtenPaths.append(path) }
                        if case let .string(relative)? = fields["relativePath"] { dailyNoteRelative = relative }
                        if fields["created"] == .boolean(true) {
                            notes.append("Создана daily-заметка: \(path).")
                        } else {
                            notes.append("Daily-заметка уже существует и не изменена: \(path).")
                        }
                        if fields["opened"] == .boolean(true) {
                            dailyNoteOpened = true
                            notes.append("Запрос на открытие заметки отправлен в Obsidian; отображение окна не проверено.")
                        }
                    }
                    if ["write_text", "write_txt"].contains(call.function.name), case let .object(fields) = value,
                       case let .string(path)? = fields["path"], dailyPath == nil || fields["verified"] == .boolean(true) {
                        writtenPaths.append(path)
                        notes.append("Записано и проверено: \(path).")
                    }
                    completed.append(target.isEmpty ? invokedName : "\(invokedName) — \(target)")
                    failures[call.function.name] = 0
                    unresolved.removeValue(forKey: failureKey)
                    output = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                } catch is CancellationError { throw CancellationError() }
                catch ToolRunnerError.denied {
                    if let operationIndex { operations[operationIndex].state = .failed }
                    throw ToolLoopError.declined
                }
                catch ToolRunnerError.timeout {
                    if let operationIndex { operations[operationIndex].state = .failed }
                    throw ToolRunnerError.timeout
                }
                catch ToolLoopError.repeatedCall { throw ToolLoopError.repeatedCall }
                catch let choice as ApplicationChoiceRequired {
                    guard let onChoice else { throw choice }
                    let result = try await onChoice(.application(choice), completed)
                    completedEffects.insert(identity)
                    if let operationIndex { operations[operationIndex].state = .confirmed }
                    resumedAfterSelection = true
                    completed.append("Выбрано приложение: \(choice.name)")
                    output = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
                }
                catch let choice as WebsiteChoiceRequired {
                    guard let onChoice else { throw choice }
                    let result = try await onChoice(.website(choice), completed)
                    completedEffects.insert(identity)
                    if let operationIndex { operations[operationIndex].state = .confirmed }
                    resumedAfterSelection = true
                    completed.append("Выбран сайт: \(choice.name)")
                    output = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
                }
                catch let error as ToolRunnerError where Self.isAuthorizationDenial(error) {
                    if let operationIndex { operations[operationIndex].state = .failed }
                    let message = error.localizedDescription
                    diagnostics[failureKey] = message
                    unresolved.removeValue(forKey: failureKey)
                    if blocked[call.function.name] != nil {
                        if completed.isEmpty { throw ToolLoopError.disallowedTool(call.function.name) }
                        let answer = Self.blockedReply(name: call.function.name, completed: completed,
                                                       truncated: outputTruncated)
                        turn.append(OllamaMessage(role: "assistant", content: answer))
                        return ToolLoopResult(reply: answer, turn: turn, completed: completed, status: .answered)
                    }
                    blocked[call.function.name] = message
                    let failure: ToolValue = .object([
                        "error": .boolean(true), "code": .string("not_authorized"),
                        "message": .string("Действие не разрешено текущим запросом; не повторяй его."),
                        "next": .string("Выбери другой шаг или ответь по уже полученным результатам."),
                    ])
                    output = String(decoding: try JSONEncoder().encode(failure), as: UTF8.self)
                }
                catch {
                    if let operationIndex { operations[operationIndex].state = .failed }
                    failures[call.function.name, default: 0] += 1
                    unresolved[failureKey] = error.localizedDescription
                    guard failures[call.function.name, default: 0] < AgentLimits.maxConsecutiveFailures else { throw ToolLoopError.repeatedFailure(call.function.name) }
                    let failure: ToolValue = .object(["error": .boolean(true), "code": .string(String(describing: type(of: error))), "message": .string("Ошибка выполнения: \(error.localizedDescription)"), "next": .string("Не повторяй тот же вызов; выбери другой шаг или честно объясни.")])
                    output = String(decoding: try JSONEncoder().encode(failure), as: UTF8.self)
                }
                let bounded = AgentLimits.boundToolOutput(output)
                if bounded != output { outputTruncated = true }
                turn.append(OllamaMessage(role: "tool", content: bounded, toolName: call.function.name, toolCallID: call.id))
            }
        }
        throw ToolLoopError.tooManyRounds
        } catch {
            guard !completed.isEmpty else { throw error }
            if let choice = error as? WebsiteChoiceRequired {
                throw PartialChoiceError(completed: completed, choice: .website(choice))
            }
            if let choice = error as? ApplicationChoiceRequired {
                throw PartialChoiceError(completed: completed, choice: .application(choice))
            }
            let cancelled = error is CancellationError
            let reason = (cancelled ? "Запрос остановлен пользователем." : error.localizedDescription) + (outputTruncated ? " Вывод инструмента сокращён." : "")
            let remaining = Self.remainingTargets(authority, completed: completed)
            let task = Self.continuationTask(text: text, effectiveTask: effectiveTask, authority: authority,
                                             completed: completed, remaining: remaining, operations: operations)
            throw PartialExecutionError(completed: completed, remaining: remaining, task: task,
                                        reason: reason, cancelled: cancelled)
        }
    }
}
