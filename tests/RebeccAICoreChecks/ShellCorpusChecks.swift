import Foundation
import RebeccAICore

private actor CorpusShellModel: OllamaChatting {
    var rounds: [[OllamaMessage]] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        rounds.append(messages)
        if rounds.count == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "run_shell", arguments: ["command": .string("printf ok"), "explanation": .string("Печать тестового текста")]))])
        }
        return OllamaMessage(role: "assistant", content: "Команда вывела ok.")
    }
}
private actor CorpusShellApprover: ToolApprover {
    let answer: Bool
    var count = 0
    init(_ answer: Bool) { self.answer = answer }
    func approve(_ request: ApprovalRequest) async throws -> Bool { count += 1; return answer }
}
private actor CorpusShellPort: ShellPort {
    var commands: [String] = []
    func run(command: String) async throws -> ShellResult { commands.append(command); return ShellResult(stdout: "ok", stderr: "", exitCode: 0, truncated: false) }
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
    let toolOutput = messages.last?.last(where: { $0.role == "tool" })?.content ?? ""
    return [
        ("corpus 26 shell refusal stops execution", declined && deniedApprovals == 1 && deniedNames == ["run_shell"] && deniedCommands.isEmpty),
        ("corpus 27 approved shell runs once with result", result?.reply.contains("ok") == true && allowedApprovals == 1 && allowedNames == ["run_shell"] && allowedCommands == ["printf ok"] && toolOutput.contains("stdout") && toolOutput.contains("exitCode")),
    ]
}
