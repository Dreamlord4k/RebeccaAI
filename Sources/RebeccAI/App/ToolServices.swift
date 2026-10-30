import Foundation
import RebeccAICore

@MainActor
final class ToolServices: ObservableObject {
    @Published var entries: [ToolLogEntry] = []
    @Published var status = ""
    @Published var logError = ""
    @Published var busy = false
    @Published var stressLabel = "Нагрузка: нет данных"
    @Published var stressDetails = ""
    private let log: ToolLog
    private let runner: ToolRunner
    private let auditWarnings: AuditWarnings
    private var task: Task<Void, Never>?
    var settings: Settings?
    var onPoseChange: ((CharacterPose) -> Void)?

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let log = ToolLog(file: support.appending(path: "RebeccAI/Native/tool-log.json"))
        self.log = log
        let warnings = AuditWarnings()
        auditWarnings = warnings
        runner = ToolRunner(registry: .builtins, approver: ApprovalCoordinator(), audit: log,
                            auditFailure: { succeeded, error in await warnings.record(succeeded: succeeded, error: error) })
        Task { await refresh() }
    }

    func refresh() async {
        do { entries = try await log.entries().reversed(); logError = "" }
        catch { logError = "Не удалось прочитать журнал: \(error.localizedDescription)" }
    }

    func start(name: String, arguments: [String: ToolValue]) {
        guard !busy, task == nil else { return }
        onPoseChange?(.thinking)
        task = Task { await invoke(name: name, arguments: arguments); task = nil }
    }

    func cancel() { task?.cancel() }

    private func invoke(name: String, arguments: [String: ToolValue]) async {
        busy = true
        status = "Выполняется…"
        defer { busy = false }
        do {
            let result = try await runner.invoke(name: name, arguments: arguments, source: .ui,
                                                 context: ToolContext(system: SystemAdapter(), files: SpotlightAdapter(), desktopFiles: DesktopFileAdapter(), desktopLinks: DesktopLinkAdapter(), obsidian: settings?.obsidian, shell: ShellExecutor(), allowReadOnlyShell: settings?.allowReadOnlyShellWithoutConfirmation ?? false))
            status = ToolResultText.render(name: name, value: result)
            onPoseChange?(.pleased)
        } catch ToolRunnerError.denied {
            status = "Действие отменено."
            onPoseChange?(.idle)
        } catch is CancellationError {
            status = "Действие отменено."
            onPoseChange?(.idle)
        } catch {
            status = "Не удалось выполнить действие: \(error.localizedDescription)"
            onPoseChange?(.error)
        }
        await refresh()
        if let warning = await auditWarnings.take() {
            let prefix = warning.succeeded ? "Действие выполнено, но" : "Действие завершилось, но"
            let message = "\(prefix) результат не удалось записать в журнал: \(warning.error)"
            logError = message
            status += "\n" + message
        }
    }
}

private actor AuditWarnings {
    private var warning: (succeeded: Bool, error: String)?
    func record(succeeded: Bool, error: String) { warning = (succeeded, error) }
    func take() -> (succeeded: Bool, error: String)? { defer { warning = nil }; return warning }
}
