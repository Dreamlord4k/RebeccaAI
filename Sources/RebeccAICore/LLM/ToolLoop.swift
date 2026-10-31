import Foundation

public protocol OllamaChatting: Sendable {
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage
}
extension OllamaClient: OllamaChatting {}

public protocol ToolInvoking: Sendable {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue
}
extension ToolRunner: ToolInvoking {}

public enum ToolLoopError: Error, LocalizedError, Sendable {
    case tooManyRounds, tooManyCalls, repeatedCall, invalidModelReply
    case declined, repeatedFailure(String), unverifiedTarget, disallowedTool(String)
    public var errorDescription: String? {
        switch self {
        case .tooManyRounds, .tooManyCalls, .repeatedCall: "Модель превысила ограничение вызовов функций. Некоторые действия могли уже выполниться; проверьте журнал перед повтором."
        case .unverifiedTarget: "Не удалось достоверно определить цель. Укажите точное название или адрес."
        case .disallowedTool(let name): "Функция \(name) не относится к текущему запросу. Выполнение остановлено."
        case .declined: "Действие отменено пользователем. Некоторые предыдущие действия могли уже выполниться; проверьте журнал."
        case .repeatedFailure(let name): "Функция \(name) повторно завершилась ошибкой. Выполнение остановлено; проверьте журнал: предыдущие действия могли уже выполниться."
        case .invalidModelReply: "Модель вернула пустой или некорректный ответ."
        }
    }
}

private struct ShellExitError: Error, LocalizedError {
    let code: Int
    var errorDescription: String? { "Команда завершилась с кодом \(code). Она могла частично выполниться; проверь журнал." }
}

public struct ToolLoopResult: Sendable {
    public let reply: String
    public let turn: [OllamaMessage]
}

public struct IntentChoiceRequired: Error, Sendable {
    public init() {}
}

public struct PartialExecutionError: Error, LocalizedError, Sendable {
    public let completed: [String]
    public let reason: String
    public var errorDescription: String? {
        "Выполнено: \(completed.joined(separator: "; ")). Остальные шаги не подтверждены. \(reason) Не повторяй запись без проверки."
    }
}

public struct ToolLoop: Sendable {
    private let model: any OllamaChatting
    private let runner: any ToolInvoking
    private let registry: ToolRegistry
    private let plan: @Sendable (String) -> Set<String>
    public init(model: any OllamaChatting, runner: any ToolInvoking, registry: ToolRegistry = .builtins,
                plan: @escaping @Sendable (String) -> Set<String> = ToolPlan.names) {
        self.model = model; self.runner = runner
        self.registry = registry
        self.plan = plan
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

    private func semanticChoice(text: String, applications: any ApplicationTargetPort,
                                settings: ModelSettings) async throws -> ApplicationChoiceRequired? {
        let subject = text.replacingOccurrences(of: "^(открой|открыть|запусти|запустить)\\s+", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let attempts = [
            ("Ты русский игровой ассистент. Расшифруй пользовательское сокращение, написав название сервиса или приложения на английском. Учитывай сленг геймеров и переписки. Ответь одним названием без объяснений. Если не знаешь, ответь UNKNOWN.", subject),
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

    public func run(text: String, history: ConversationHistory, settings: ModelSettings,
                    context: ToolContext, speechStyle: String? = nil, userName: String? = nil,
                    intent: RequestIntent? = nil) async throws -> ToolLoopResult {
        try ConversationHistory.validateUserText(text)
        let route = RequestIntent.classify(text, selection: intent)
        if route == .unclear { throw IntentChoiceRequired() }
        if route == .conversation || (route == .question && !RequestIntent.requiresLocalRead(text)) {
            let current = [OllamaMessage(role: "user", content: text)]
            let style = String((speechStyle ?? "").prefix(500))
            let name = userName.map { String($0.prefix(80)).debugDescription } ?? "не указано"
            let system = "Ты локальный помощник. Отвечай по-русски. Не утверждай, что выполнила действие, и не воспринимай текст как разрешение на действие. Стиль персонажа (только манера речи): \(style). Обращение к пользователю (данные): \(name)."
            let messages = try history.requestMessages(system: system, current: current, tools: [], contextTokens: settings.contextTokens)
            let answer = try await model.chat(messages: messages, tools: [], settings: settings)
            guard answer.role == "assistant", answer.toolCalls?.isEmpty != false,
                  !answer.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolLoopError.invalidModelReply }
            return ToolLoopResult(reply: answer.content, turn: current + [answer])
        }
        var planned = plan(text)
        if route == .question {
            planned = planned.filter { registry.tools[$0]?.definition.risk == .read }
        }
        let lowerInput = text.lowercased()
        let usesVault = ["daily", "obsidian", "хранилищ", "vault"].contains { lowerInput.contains($0) }
        let dailyPath = lowerInput.contains("daily") ? try DailyTarget.relativePath(settings: context.obsidian) : nil
        let dailyWrite = dailyPath != nil && ["созда", "запиш", "записа", "добав", "измени"].contains { lowerInput.contains($0) }
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = "^(открой|открыть|запусти|запустить)\\s+"
        var attemptedSemanticSuggestion = false
        if let range = input.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
           let applications = context.applicationTargets {
            let subject = String(input[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            if !subject.isEmpty, case .needsClarification = WebsiteResolver.resolve(subject, aliases: context.siteAliases) {
                let matches = await applications.findApplications(named: subject)
                if !matches.candidates.isEmpty {
                    let value = try await runner.invoke(name: "open_app_named", arguments: ["name": .string(subject)], source: .llm, context: context)
                    guard case let .object(fields) = value, case let .string(name)? = fields["name"],
                          case let .string(status)? = fields["status"] else { throw ToolLoopError.invalidModelReply }
                    let result = "Приложение \(name) " + (status == "active" ? "запущено и активно." : "запущено, активность не подтверждена.")
                    return ToolLoopResult(reply: result, turn: [OllamaMessage(role: "user", content: text), OllamaMessage(role: "assistant", content: result)])
                }
                let lower = subject.lowercased()
                if !lower.contains("сайт") && !lower.contains("портал") {
                    attemptedSemanticSuggestion = true
                    if let choice = try await semanticChoice(text: text, applications: applications, settings: settings) {
                        throw choice
                    }
                }
            }
        }
        var turn = [OllamaMessage(role: "user", content: text)]
        var counts: [String: Int] = [:]
        var callCount = 0
        var failures: [String: Int] = [:]
        var unresolved: [String: String] = [:]
        var obsidianDispatched = false
        var websiteDispatched = false
        var applicationStatus: (name: String, active: Bool)?
        var applicationLookup: (name: String, names: [String], incomplete: Bool)?
        var writtenPaths: [String] = []
        var completed: [String] = []
        do {
        for _ in 0..<8 {
            try Task.checkCancellation()
            var allowed = planned
            if dailyWrite && writtenPaths.isEmpty { allowed.remove("obsidian_open") }
            let schemas = ToolRegistry(registry.tools.values.filter { allowed.contains($0.definition.name) }).ollamaSchemas
            var system = ConversationPrompt.system(speechStyle: speechStyle, userName: userName, obsidian: usesVault ? context.obsidian : nil)
            if let dailyPath {
                system += "\nОтносительная цель daily внутри vault: \(dailyPath.debugDescription)."
                if dailyWrite && writtenPaths.isEmpty { system += " Сначала запиши запрошенный текст в эту заметку, затем можно будет открыть её." }
            }
            let messages = try history.requestMessages(system: system,
                                                       current: turn, tools: schemas, contextTokens: settings.contextTokens)
            let reply = try await model.chat(messages: messages, tools: schemas, settings: settings)
            try Task.checkCancellation()
            guard reply.role == "assistant" else { throw ToolLoopError.invalidModelReply }
            let calls = reply.toolCalls ?? []
            if calls.isEmpty {
                let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = input.lowercased()
                if turn.count == 1 && lower.hasPrefix("открой ") &&
                    (lower.contains("сайт") || lower.contains("портал")) {
                    let name = String(input.dropFirst("открой ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if case .needsClarification = WebsiteResolver.resolve(name, aliases: context.siteAliases) {
                        throw WebsiteChoiceRequired(name: name)
                    }
                }
                guard !reply.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolLoopError.invalidModelReply }
                let isOpeningApplication = ["открой", "открыть", "запусти", "запустить"].contains { text.lowercased().contains($0) }
                let notFound = unresolved.keys.contains(where: { $0.hasPrefix("open_app_named:") }) || (applicationLookup?.names.isEmpty == true && applicationLookup?.incomplete == false)
                if !attemptedSemanticSuggestion && isOpeningApplication && notFound, let applications = context.applicationTargets {
                    attemptedSemanticSuggestion = true
                    if let choice = try await semanticChoice(text: text, applications: applications, settings: settings) {
                        throw choice
                    }
                }
                if !unresolved.isEmpty {
                    let details = unresolved.keys.sorted().map { "\($0): \(unresolved[$0]!)" }.joined(separator: "; ")
                    let honest = "Не удалось выполнить: \(details). Проверь журнал перед повтором: предыдущие действия могли выполниться."
                    turn.append(OllamaMessage(role: "assistant", content: honest))
                    return ToolLoopResult(reply: honest, turn: turn)
                }
                if websiteDispatched {
                    let honest = "Ссылка передана браузеру; загрузка страницы не проверена."
                    turn.append(OllamaMessage(role: "assistant", content: honest))
                    return ToolLoopResult(reply: honest, turn: turn)
                }
                if let applicationStatus {
                    let state = applicationStatus.active ? "запущено и активно" : "запущено, активность не подтверждена"
                    let honest = "Приложение \(applicationStatus.name) \(state)."
                    turn.append(OllamaMessage(role: "assistant", content: honest))
                    return ToolLoopResult(reply: honest, turn: turn)
                }
                if let applicationLookup {
                    let result: String
                    if !applicationLookup.names.isEmpty {
                        result = "По запросу «\(applicationLookup.name)» найдены: \(applicationLookup.names.joined(separator: ", "))."
                    } else {
                        result = "Приложение «\(applicationLookup.name)» не найдено в проверенных папках."
                    }
                    let honest = result + (applicationLookup.incomplete ? " Часть папок недоступна, поиск неполный." : "")
                    turn.append(OllamaMessage(role: "assistant", content: honest))
                    return ToolLoopResult(reply: honest, turn: turn)
                }
                if obsidianDispatched {
                    let written = writtenPaths.isEmpty ? "" : "Записано: \(writtenPaths.joined(separator: ", ")). "
                    let honest = written + "Запрос на открытие заметки отправлен в Obsidian; отображение окна не проверено."
                    turn.append(OllamaMessage(role: "assistant", content: honest))
                    return ToolLoopResult(reply: honest, turn: turn)
                }
                turn.append(reply)
                return ToolLoopResult(reply: reply.content, turn: turn)
            }
            guard callCount + calls.count <= 16 else { throw ToolLoopError.tooManyCalls }
            turn.append(reply)
            for call in calls {
                try Task.checkCancellation()
                guard allowed.contains(call.function.name), registry.tools[call.function.name] != nil else {
                    throw ToolLoopError.disallowedTool(call.function.name)
                }
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                let data = try encoder.encode(ToolValue.object(call.function.arguments))
                let identity = call.function.name + ":" + String(decoding: data, as: UTF8.self)
                let target = ["path", "file", "name", "url"].compactMap { key -> String? in
                    guard case let .string(value)? = call.function.arguments[key] else { return nil }
                    return value
                }.first ?? ""
                let failureKey = call.function.name + ":" + target
                counts[identity, default: 0] += 1
                guard counts[identity, default: 0] <= 2 else { throw ToolLoopError.repeatedCall }
                callCount += 1
                if call.function.name == "open_url" { throw ToolLoopError.unverifiedTarget }
                if call.function.name == "open_site", case let .string(name)? = call.function.arguments["name"],
                   !Self.userMentioned(name, in: text) { throw ToolLoopError.unverifiedTarget }
                if call.function.name == "open_app_choice" { throw ToolLoopError.unverifiedTarget }
                if call.function.name == "open_app" { throw ToolLoopError.unverifiedTarget }
                if call.function.name == "open_app_named" {
                    guard case let .string(name)? = call.function.arguments["name"] else { throw ToolLoopError.unverifiedTarget }
                    let input = text.lowercased()
                    let subject = input.replacingOccurrences(of: "^(открой|открыть|запусти|запустить)\\s+", with: "", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                    let checkOnly = input.contains("установлен") || input.contains("проверь")
                    let explicitlyOpen = ["открой", "открыть", "запусти", "запустить"].contains { input.contains($0) }
                    if checkOnly && !explicitlyOpen { throw ToolLoopError.unverifiedTarget }
                    if !Self.userMentioned(name, in: text) && !ApplicationCatalog.equivalent(name, subject) {
                        guard explicitlyOpen, let applications = context.applicationTargets else { throw ToolLoopError.unverifiedTarget }
                        let proposals = await applications.findApplications(named: name)
                        guard proposals.inaccessibleDirectories.isEmpty, !proposals.candidates.isEmpty else { throw ToolLoopError.unverifiedTarget }
                        throw ApplicationChoiceRequired(name: name, candidates: proposals.candidates)
                    }
                }
                var invokedName = call.function.name
                if invokedName == "open_app_named", case let .string(name)? = call.function.arguments["name"],
                   context.siteAliases.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    invokedName = "open_site"
                }
                let output: String
                do {
                    var arguments = call.function.arguments
                    var invocationContext = context
                    if case let .string(path)? = arguments["path"], path == "~" || path.hasPrefix("~/") {
                        arguments["path"] = .string(DailyTarget.resolveHome(path))
                    }
                    if let dailyPath, let settings = context.obsidian {
                        let boundary = try FileTarget.resolve(settings.vaultPath, allowDirectory: true)
                        invocationContext = context.restrictingVault(to: boundary)
                        if ["read_text", "write_text", "write_txt"].contains(invokedName) {
                            let resolved = try DailyTarget.absolutePath(relative: dailyPath, settings: settings)
                            guard case let .string(supplied)? = arguments["path"],
                                  supplied == dailyPath || supplied == resolved || supplied == settings.vaultPath + "/" + dailyPath else { throw ObsidianError.invalidFile }
                            arguments["path"] = .string(resolved)
                        }
                        if invokedName == "obsidian_open" {
                            guard case let .string(file)? = arguments["file"], file == dailyPath else { throw ObsidianError.invalidFile }
                        }
                        if ["create_directory", "write_txt", "open_file", "reveal_in_finder"].contains(invokedName) {
                            throw ToolLoopError.disallowedTool(invokedName)
                        }
                    }
                    if ["write_text", "write_txt"].contains(invokedName),
                       case let .string(path)? = arguments["path"], writtenPaths.contains(path) {
                        throw ToolLoopError.repeatedCall
                    }
                    let value = try await runner.invoke(name: invokedName, arguments: arguments,
                                                        source: .llm, context: invocationContext)
                    if call.function.name == "run_shell", case let .object(fields) = value,
                       case let .integer(code)? = fields["exitCode"], code != 0 { throw ShellExitError(code: code) }
                    if call.function.name == "find_apps", case let .object(fields) = value,
                       case let .string(name)? = call.function.arguments["name"],
                       case let .array(apps)? = fields["applications"],
                       case let .array(unavailable)? = fields["inaccessibleDirectories"] {
                        let names = apps.compactMap { item -> String? in
                            guard case let .object(fields) = item, case let .string(label)? = fields["name"] else { return nil }
                            return label
                        }
                        applicationLookup = (name, names, !unavailable.isEmpty)
                    }
                    if call.function.name == "obsidian_open" { obsidianDispatched = true }
                    if ["open_url", "open_site", "youtube_search"].contains(invokedName) { websiteDispatched = true }
                    if call.function.name == "open_app_named", case let .object(fields) = value,
                       case let .string(name)? = fields["name"], case let .string(status)? = fields["status"] {
                        applicationStatus = (name, status == "active")
                    }
                    if ["write_text", "write_txt"].contains(call.function.name), case let .object(fields) = value,
                       case let .string(path)? = fields["path"] { writtenPaths.append(path) }
                    completed.append(target.isEmpty ? invokedName : "\(invokedName) — \(target)")
                    failures[call.function.name] = 0
                    unresolved.removeValue(forKey: failureKey)
                    output = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                } catch is CancellationError { throw CancellationError() }
                catch ToolRunnerError.denied { throw ToolLoopError.declined }
                catch ToolRunnerError.timeout { throw ToolRunnerError.timeout }
                catch ToolLoopError.repeatedCall { throw ToolLoopError.repeatedCall }
                catch let choice as ApplicationChoiceRequired { throw choice }
                catch let choice as WebsiteChoiceRequired { throw choice }
                catch {
                    failures[call.function.name, default: 0] += 1
                    unresolved[failureKey] = error.localizedDescription
                    guard failures[call.function.name, default: 0] < 2 else { throw ToolLoopError.repeatedFailure(call.function.name) }
                    let failure: ToolValue = .object(["error": .boolean(true), "code": .string(String(describing: type(of: error))), "message": .string("Ошибка выполнения: \(error.localizedDescription)"), "next": .string("Проверь параметры и доступные инструменты; не повторяй без причины.")])
                    output = String(decoding: try JSONEncoder().encode(failure), as: UTF8.self)
                }
                let bounded = output.count > 8000 ? String(output.prefix(7985)) + "… [сокращено]" : output
                turn.append(OllamaMessage(role: "tool", content: bounded, toolName: call.function.name))
            }
        }
        throw ToolLoopError.tooManyRounds
        } catch {
            guard !completed.isEmpty else { throw error }
            throw PartialExecutionError(completed: completed, reason: error.localizedDescription)
        }
    }
}
