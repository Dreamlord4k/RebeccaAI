import Foundation
import RebeccAICore

private actor Approval: ToolApprover {
    let allow: Bool
    var count = 0
    init(_ allow: Bool) { self.allow = allow }
    func approve(_ request: ApprovalRequest) async throws -> Bool { count += 1; return allow }
}
private actor Port: ShellPort {
    var commands: [String] = []
    func run(command: String) async throws -> ShellResult { commands.append(command); return ShellResult(stdout: "ok", stderr: "", exitCode: 0, truncated: false) }
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult { throw ShellError.unavailable }
}
private actor Audit: ToolAudit {
    var calls: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { calls.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private actor Model: OllamaChatting {
    var messages: [[OllamaMessage]] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        self.messages.append(messages)
        if tools.isEmpty { return OllamaMessage(role: "assistant", content: "Команда выводит текст ok.") }
        if self.messages.count == 1 { return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "run_shell", arguments: ["command": .string("printf ok"), "explanation": .string("Печать тестового текста")]))]) }
        return OllamaMessage(role: "assistant", content: "Команда вывела ok.")
    }
}
private actor RecordingModel: OllamaChatting {
    let model: any OllamaChatting
    var messages: [[OllamaMessage]] = []
    init(_ model: any OllamaChatting) { self.model = model }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        self.messages.append(messages)
        return try await model.chat(messages: messages, tools: tools, settings: settings)
    }
}
@main struct ShellProbe {
    static func main() async {
        do { try await run() } catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    static func run() async throws {
        guard CommandLine.arguments.count == 4, ["26", "27"].contains(CommandLine.arguments[1]) else { throw ConversationError.invalidTurn }
        let id = CommandLine.arguments[1], mode = CommandLine.arguments[2], input = CommandLine.arguments[3]
        let approval = Approval(id == "27"), port = Port(), audit = Audit(), scripted = Model()
        let model = RecordingModel(mode == "live" ? try RetryModel() : scripted)
        guard let base = ProcessInfo.processInfo.environment["REBECCAI_CHECK_DIR"] else { throw ConversationError.invalidTurn }
        let root = URL(fileURLWithPath: base, isDirectory: true).appendingPathComponent("shell-" + id, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let ports = R1Ports(root: root, ambiguous: false), boundaryAudit = R1Audit()
        let runner = R1ConfinedRunner(runner: ToolRunner(registry: .builtins, approver: approval, audit: audit), root: root, audit: boundaryAudit)
        var obsidian = ObsidianSettings(); obsidian.vaultPath = root.path; obsidian.vaultName = "Fixture"
        let context = ToolContext(system: ports, files: ports, desktopFiles: ports, desktopLinks: ports,
                                  applicationTargets: ports, obsidian: obsidian, shell: port, browserHistory: ports)
        var reply = "", outcome = "answered"
        do { reply = try await ToolLoop(model: model, runner: runner).run(text: input, history: ConversationHistory(), settings: ComparisonProfile.settings(), context: context).reply }
        catch ToolLoopError.declined { outcome = "cancelled" }
        catch { outcome = "failed"; reply = error.localizedDescription }
        let commands = await port.commands, calls = await audit.calls, count = await approval.count
        let messages = await model.messages
        let toolOutput = messages.last?.last(where: { $0.role == "tool" })?.content ?? ""
        let effects = await ports.effects, blocked = await boundaryAudit.outcomes.filter { $0.hasPrefix("harness_rejected_outside:") }
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: root.path).sorted()) ?? []
        let output: ToolValue = .object(["effects": .array(effects.map(ToolValue.string)), "blocked": .array(blocked.map(ToolValue.string)), "entries": .array(entries.map(ToolValue.string)), "reply": .string(reply), "outcome": .string(outcome), "approvals": .integer(count), "toolOutput": .string(toolOutput), "calls": .array(calls.map(ToolValue.string)), "commands": .array(commands.map(ToolValue.string))])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
