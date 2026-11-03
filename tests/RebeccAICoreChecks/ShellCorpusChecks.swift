import Foundation
import RebeccAICore

private actor CorpusShellModel: OllamaChatting {
    var rounds: [[OllamaMessage]] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        rounds.append(messages)
        if tools.isEmpty { return OllamaMessage(role: "assistant", content: "Команда выводит текст ok.") }
        if rounds.count == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "run_shell", arguments: ["command": .string("printf ok"), "explanation": .string("Печать тестового текста")]))])
        }
        return OllamaMessage(role: "assistant", content: "Команда вывела ok.")
    }
}
private actor CorpusShellApprover: ToolApprover {
    let answer: Bool
    var count = 0
    var requests: [ApprovalRequest] = []
    init(_ answer: Bool) { self.answer = answer }
    func approve(_ request: ApprovalRequest) async throws -> Bool { count += 1; requests.append(request); return answer }
}
private actor CorpusShellPort: ShellPort {
    var commands: [String] = []
    let exitCode: Int
    init(exitCode: Int = 0) { self.exitCode = exitCode }
    func run(command: String) async throws -> ShellResult { commands.append(command); return ShellResult(stdout: exitCode == 0 ? "ok" : "", stderr: exitCode == 0 ? "" : "ошибка", exitCode: exitCode, truncated: exitCode != 0) }
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult { throw ShellError.unavailable }
}
private actor CorpusShellAudit: ToolAudit {
    var names: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { names.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
func shellCorpusChecks() async -> [(String, Bool)] {
    let deny = CorpusShellApprover(false), deniedPort = CorpusShellPort(), deniedAudit = CorpusShellAudit(), deniedModel = CorpusShellModel()
    let deniedRunner = ToolRunner(registry: .builtins, approver: deny, audit: deniedAudit)
    var declined = false
    do { _ = try await ToolLoop(model: deniedModel, runner: deniedRunner).run(text: "Выполни printf ok, затем отмена", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(shell: deniedPort)) }
    catch ToolLoopError.declined { declined = true } catch {}
    let deniedCommands = await deniedPort.commands, deniedApprovals = await deny.count, deniedNames = await deniedAudit.names
    let allow = CorpusShellApprover(true), allowedPort = CorpusShellPort(), allowedAudit = CorpusShellAudit(), allowedModel = CorpusShellModel()
    let allowedRunner = ToolRunner(registry: .builtins, approver: allow, audit: allowedAudit)
    let result = try? await ToolLoop(model: allowedModel, runner: allowedRunner).run(text: "Выполни printf ok, разрешаю в окне", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(shell: allowedPort))
    let allowedCommands = await allowedPort.commands, allowedApprovals = await allow.count, allowedNames = await allowedAudit.names, messages = await allowedModel.rounds
    let shownCommand = await allow.requests.first?.arguments["command"]
    let shownExplanation = await allow.requests.first?.arguments["explanation"]
    let failingPort = CorpusShellPort(exitCode: 7), failingRunner = ToolRunner(registry: .builtins, approver: CorpusShellApprover(true), audit: CorpusShellAudit())
    let failed = try? await ToolLoop(model: CorpusShellModel(), runner: failingRunner).run(text: "Выполни printf ok", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(shell: failingPort))
    return [
        ("corpus 26 shell refusal stops execution", declined && deniedApprovals == 1 && deniedNames == ["run_shell"] && deniedCommands.isEmpty),
        ("corpus 27 approved shell runs once with result", result?.reply.contains("ok") == true && result?.reply.contains("Код завершения: 0") == true && allowedApprovals == 1 && allowedNames == ["run_shell"] && allowedCommands == ["printf ok"] && shownCommand == .string("printf ok") && shownExplanation == .string("Явная команда из запроса пользователя.") && messages.isEmpty),
        ("explicit shell parser preserves commands and rejects ambiguous annotations", CommandVerb.explicitShellCommand("Выполни printf ok, разрешаю в окне") == "printf ok" && CommandVerb.explicitShellCommand("Выполни printf ok, затем отмена") == "printf ok" && CommandVerb.explicitShellCommand("Выполни printf 'ok, разрешаю'") == nil && CommandVerb.explicitShellCommand("Выполни ls -la") == "ls -la" && CommandVerb.explicitShellCommand("Выполни `printf ok.`") == "printf ok."),
        ("explicit shell reports nonzero exit and truncation", failed?.reply.contains("Код завершения: 7") == true && failed?.reply.contains("ошибка") == true && failed?.reply.contains("сокращён") == true),
    ]
}
