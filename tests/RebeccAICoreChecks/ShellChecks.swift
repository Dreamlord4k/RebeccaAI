import Foundation
import RebeccAICore

private actor ShellProbe: ShellPort {
    var calls: [String] = []
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult {
        calls.append(command.executable + " " + command.arguments.joined(separator: " "))
        return ShellResult(stdout: "ok", stderr: "", exitCode: 0, truncated: false)
    }
    func run(command: String) async throws -> ShellResult {
        calls.append(command)
        return ShellResult(stdout: "ok", stderr: "", exitCode: 0, truncated: false)
    }
}
private struct ShellAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct ShellApprover: ToolApprover {
    let allow: Bool
    func approve(_ request: ApprovalRequest) async throws -> Bool {
        guard request.preview.contains("printf ok"), request.preview.contains("Проверка"),
              request.preview.contains("сети") else { throw ShellError.invalidCommand }
        return allow
    }
}
func shellChecks() async -> [(String, Bool)] {
    let probe = ShellProbe(), context = ToolContext(shell: ShellProbe())
    let arguments: [String: ToolValue] = ["command": .string("printf ok"), "explanation": .string("Проверка")]
    let denied = ToolRunner(registry: .builtins, approver: ShellApprover(allow: false), audit: ShellAudit())
    var rejected = false
    do { _ = try await denied.invoke(name: "run_shell", arguments: arguments, source: .ui, context: ToolContext(shell: probe)) }
    catch ToolRunnerError.denied { rejected = true } catch {}
    let noExecution = await probe.calls.isEmpty
    let accepted = ToolRunner(registry: .builtins, approver: ShellApprover(allow: true), audit: ShellAudit())
    let result = try? await accepted.invoke(name: "run_shell", arguments: arguments, source: .ui, context: ToolContext(shell: probe))
    let calls = await probe.calls
    var invalid = false
    do { _ = try await accepted.invoke(name: "run_shell", arguments: ["command": .string("printf ok"), "explanation": .string(" ")], source: .ui, context: context) }
    catch ShellError.invalidCommand { invalid = true } catch ToolRunnerError.invalidArguments { invalid = true } catch {}
    var shellTimeout = false
    let started = Date()
    do { _ = try await ShellExecutor(timeoutSeconds: 1).run(command: "/bin/sleep 3") }
    catch ShellError.timeout { shellTimeout = Date().timeIntervalSince(started) < 3 } catch {}
    return [
        ("shell denial prevents execution", rejected && noExecution),
        ("approved shell receives exact command", calls == ["printf ok"] && result != nil),
        ("shell requires meaningful explanation", invalid),
        ("shell process uses configured timeout", shellTimeout),
    ]
}
