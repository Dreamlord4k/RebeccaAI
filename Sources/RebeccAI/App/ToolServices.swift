import Foundation
import RebeccAICore

@MainActor
final class ToolServices: ObservableObject {
    @Published var entries: [ToolLogEntry] = []
    @Published var status = ""
    @Published var logError = ""
    @Published var busy = false
    private let log: ToolLog
    private let runner: ToolRunner
    private var task: Task<Void, Never>?
    var settings: Settings?

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let log = ToolLog(file: support.appending(path: "RebeccAI/Native/tool-log.json"))
        self.log = log
        runner = ToolRunner(registry: .builtins, approver: ApprovalCoordinator(), audit: log)
        Task { await refresh() }
    }

    func refresh() async {
        do { entries = try await log.entries().reversed(); logError = "" }
        catch { logError = "Не удалось прочитать журнал: \(error.localizedDescription)" }
    }

    func start(name: String, arguments: [String: ToolValue]) {
        guard !busy, task == nil else { return }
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
        } catch ToolRunnerError.denied {
            status = "Действие отменено."
        } catch is CancellationError {
            status = "Действие отменено."
        } catch {
            status = "Не удалось выполнить действие: \(error.localizedDescription)"
        }
        await refresh()
    }
}
