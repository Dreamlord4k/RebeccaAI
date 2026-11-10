import Foundation
import RebeccAICore

private actor OfflineModel: OllamaChatting {
    var calls = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        calls += 1
        throw OllamaError.unavailable
    }
}

private actor LocalDailyModel: OllamaChatting {
    var requests = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests += 1
        if requests == 1 {
            return OllamaMessage(role: "assistant", content: "",
                                 toolCalls: [.init(function: .init(name: "daily_note",
                                                                  arguments: ["text": .string(""), "open": .boolean(false)]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово")
    }
}

private actor LocalRunner: ToolInvoking {
    var names: [String] = []
    var arguments: [[String: ToolValue]] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        names.append(name)
        self.arguments.append(arguments)
        switch name {
        case "system_stats":
            return .object(["cpu_percent": .number(12.5), "memory_used_bytes": .integer(8_000_000_000),
                            "memory_total_bytes": .integer(16_000_000_000), "disk_available_bytes": .integer(100_000_000_000),
                            "disk_total_bytes": .integer(500_000_000_000), "battery_percent": .number(80),
                            "on_battery": .boolean(false)])
        case "open_site":
            return .object(["urlDispatched": .boolean(true)])
        case "open_app_named":
            return .object(["name": .string("Telegram"), "status": .string("active")])
        default:
            return .null
        }
    }
}

private struct LocalAppPort: ApplicationTargetPort {
    func findApplications(named name: String) async -> ApplicationCatalogResult {
        let candidate = TargetCandidate(id: "telegram", label: "Telegram", kind: .application,
                                        source: .applicationCatalog, address: "/Applications/Telegram.app",
                                        bundleIdentifier: "org.telegram.desktop")
        return ApplicationCatalogResult(candidates: name == "Telegram" ? [candidate] : [], inaccessibleDirectories: [])
    }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus {
        ApplicationLaunchStatus(processID: 42, isActive: true)
    }
}

private struct LocalAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct LocalApproval: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { true }
}
private actor LocalShell: ShellPort {
    var commands: [String] = []
    func run(command: String) async throws -> ShellResult {
        commands.append(command)
        return ShellResult(stdout: "ok", stderr: "", exitCode: 0, truncated: false)
    }
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult { throw ShellError.unavailable }
}

func localActionChecks() async -> [(String, Bool)] {
    let offline = OfflineModel(), localOffline = OfflineModel(), runner = LocalRunner()
    let stats = try? await ToolLoop(model: offline, runner: runner).run(
        text: "Сколько свободной памяти?", history: ConversationHistory(), settings: ModelSettings(),
        context: ToolContext())
    let statsNames = await runner.names
    let statsOffline = stats?.reply.contains("RAM:") == true && statsNames == ["system_stats"]

    let aliasRunner = LocalRunner()
    let alias = try? await ToolLoop(model: localOffline, runner: aliasRunner).run(
        text: "Открой ulearn", history: ConversationHistory(), settings: ModelSettings(),
        context: ToolContext(siteAliases: [SiteAlias(name: "ulearn", url: "https://ulearn.me")]))
    let aliasNames = await aliasRunner.names
    let aliasOffline = alias?.reply.contains("Ссылка передана") == true && aliasNames == ["open_site"]

    let appRunner = LocalRunner()
    let app = try? await ToolLoop(model: localOffline, runner: appRunner).run(
        text: "Открой Telegram", history: ConversationHistory(), settings: ModelSettings(),
        context: ToolContext(applicationTargets: LocalAppPort()))
    let appNames = await appRunner.names
    let appOffline = app?.reply.contains("запущено и активно") == true && appNames == ["open_app_named"]

    let dailyRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/local-daily-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dailyRoot) }
    var dailyCreated = false
    do {
        try FileManager.default.createDirectory(at: dailyRoot, withIntermediateDirectories: true)
        var settings = ObsidianSettings(); settings.vaultPath = dailyRoot.path; settings.vaultName = "Test"
        let path = try DailyTarget.absolutePath(relative: try DailyTarget.relativePath(settings: settings), settings: settings)
        let daily = try? await ToolLoop(model: LocalDailyModel(), runner: ToolRunner(registry: .builtins, approver: LocalApproval(), audit: LocalAudit())).run(
            text: "Создай сегодняшнюю заметку", history: ConversationHistory(), settings: ModelSettings(),
            context: ToolContext(obsidian: settings))
        dailyCreated = daily?.reply.contains("Создана daily-заметка") == true && FileManager.default.fileExists(atPath: path)
    } catch { dailyCreated = false }

    let shellPort = LocalShell()
    let shell = try? await ToolLoop(model: localOffline, runner: ToolRunner(registry: .builtins, approver: LocalApproval(), audit: LocalAudit())).run(
        text: "Выполни `printf ok.`", history: ConversationHistory(), settings: ModelSettings(),
        context: ToolContext(shell: shellPort))
    let shellCommands = await shellPort.commands
    let shellOffline = shell?.reply.contains("Код завершения: 0") == true && shellCommands == ["printf ok."]

    let shellPath = try? await ShellExecutor(timeoutSeconds: 5).run(command: "printf '%s' \"$PATH\"")
    let pathIncludesBrew = shellPath?.stdout.contains("/opt/homebrew/bin") == true &&
        shellPath?.stdout.contains("/usr/local/bin") == true

    let localCalls = await localOffline.calls
    return [
        ("offline system question falls back to a local read", statsOffline),
        ("offline known alias opens without a model", aliasOffline),
        ("offline known application opens without a model", appOffline),
        ("daily creation uses the typed tool through the runner", dailyCreated),
        ("offline explicit shell keeps exact backtick command", shellOffline),
        ("local paths do not call the offline model", localCalls == 0),
        ("shell executor exposes Homebrew paths without loading profiles", pathIncludesBrew),
    ]
}
