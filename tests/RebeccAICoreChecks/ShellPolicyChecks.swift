import Foundation
import RebeccAICore

private actor PolicyProbe: ShellPort {
    var readOnly: [ReadOnlyCommand] = []
    var shells = 0
    func run(command: String) async throws -> ShellResult { shells += 1; return ShellResult(stdout: "", stderr: "", exitCode: 0, truncated: false) }
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult { readOnly.append(command); return ShellResult(stdout: "", stderr: "", exitCode: 0, truncated: false) }
}
private actor PolicyApprover: ToolApprover {
    var calls = 0
    func approve(_ request: ApprovalRequest) async throws -> Bool { calls += 1; return false }
}
private struct PolicyAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
func shellPolicyChecks() async -> [(String, Bool)] {
    let accepted = ["ls", "ls -la", "ls -la \"/tmp/тест file\"", "ps -axo pid,pcpu,rss,comm", "df -kP /", "mdfind -0 -name \"тест файл\""]
    let rejected = ["ls; whoami", "ls | cat", "ls $(whoami)", "ls `id`", "ls\nwhoami", "ls -la /tmp;id", "ls -la -R", "ps -axo pid,pcpu,rss,comm;id", "df -kP /tmp", "mdfind -0 -name \"*.txt\"", "mdfind -0 -name \"x$HOME\"", "ls -la \"/tmp/a\\b\""]
    let parse = accepted.allSatisfy { ShellPolicy.parse($0) != nil } && rejected.allSatisfy { ShellPolicy.parse($0) == nil }
    let probe = PolicyProbe(), approval = PolicyApprover()
    let runner = ToolRunner(registry: .builtins, approver: approval, audit: PolicyAudit())
    func args(_ command: String) -> [String: ToolValue] { ["command": .string(command), "explanation": .string("Проверить")] }
    var defaultDenied = false
    do { _ = try await runner.invoke(name: "run_shell", arguments: args("ls"), source: .ui, context: ToolContext(shell: probe)) }
    catch ToolRunnerError.denied { defaultDenied = true } catch {}
    let bypassResult = try? await runner.invoke(name: "run_shell", arguments: args("ls -la"), source: .ui,
                                                context: ToolContext(shell: probe, allowReadOnlyShell: true))
    var unsafeDenied = false
    do { _ = try await runner.invoke(name: "run_shell", arguments: args("ls; whoami"), source: .ui,
                                     context: ToolContext(shell: probe, allowReadOnlyShell: true)) }
    catch ToolRunnerError.denied { unsafeDenied = true } catch {}
    let readOnly = await probe.readOnly, shells = await probe.shells, approvals = await approval.calls
    return [
        ("read-only policy permits only documented grammar", parse),
        ("read-only bypass defaults off", defaultDenied),
        ("enabled bypass directly executes approved program", bypassResult != nil && readOnly.count == 1 && readOnly[0].executable == "/bin/ls" && readOnly[0].arguments == ["-la"]),
        ("unsafe command still requires confirmation", unsafeDenied && shells == 0 && approvals == 2),
    ]
}
