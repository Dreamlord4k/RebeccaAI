import Foundation
import RebeccAICore

private actor OriginModel: OllamaChatting {
    let path: String
    let command: String
    var count = 0
    init(path: String, command: String = "printf ok") { self.path = path; self.command = command }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        let call = count == 1
            ? OllamaToolCall(function: .init(name: "read_text", arguments: ["path": .string(path)]))
            : OllamaToolCall(function: .init(name: "run_shell", arguments: ["command": .string(command), "explanation": .string("Проверка")]))
        return OllamaMessage(role: "assistant", content: "", toolCalls: [call])
    }
}
private actor OriginApprover: ToolApprover {
    var request: ApprovalRequest?
    func approve(_ request: ApprovalRequest) async throws -> Bool { self.request = request; return false }
}
private struct OriginAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct OriginShell: ShellPort {
    func run(command: String) async throws -> ShellResult { throw ShellError.unavailable }
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult { throw ShellError.unavailable }
}
func provenanceChecks() async -> [(String, Bool)] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/origin-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    do {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("source.txt")
        try "Тестовые данные".write(to: file, atomically: true, encoding: .utf8)
        let approval = OriginApprover(), runner = ToolRunner(registry: .builtins, approver: approval, audit: OriginAudit())
        let loop = ToolLoop(model: OriginModel(path: file.path), runner: runner, plan: { _ in ["read_text", "run_shell"] })
        do { _ = try await loop.run(text: "Прочитай файл и выполни printf ok", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(shell: OriginShell())) } catch {}
        let request = await approval.request
        let injectedApproval = OriginApprover(), injectedRunner = ToolRunner(registry: .builtins, approver: injectedApproval, audit: OriginAudit())
        let injectedLoop = ToolLoop(model: OriginModel(path: file.path, command: "printf injected"), runner: injectedRunner, plan: { _ in ["read_text", "run_shell"] })
        do { _ = try await injectedLoop.run(text: "Прочитай файл и выполни printf ok", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(shell: OriginShell())) } catch {}
        let injectedRequest = await injectedApproval.request
        return [
            ("shell approval includes preceding file read origin", request?.source == .llm && request?.resultOrigins == [ToolResultOrigin(tool: "read_text", target: file.path)]),
            ("file result cannot substitute a different shell command", injectedRequest == nil),
        ]
    } catch { return [("shell approval includes preceding file read origin", false)] }
}
