import Foundation
import RebeccAICore

private actor SystemFixture: SystemPort {
    var requests: [String] = []
    func statistics() async throws -> SystemSnapshot { SystemSnapshot(cpuPercent: nil, memoryUsedBytes: nil, memoryTotalBytes: nil, diskAvailableBytes: nil, diskTotalBytes: nil, batteryPercent: nil, onBattery: nil) }
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] {
        requests.append("\(sort):\(limit)")
        return Array([ProcessSnapshot(pid: 1, name: "A", cpuPercent: 30, memoryBytes: 3), ProcessSnapshot(pid: 2, name: "B", cpuPercent: 20, memoryBytes: 2), ProcessSnapshot(pid: 3, name: "C", cpuPercent: 10, memoryBytes: 1)].prefix(limit))
    }
}
private actor ProcessAudit: ToolAudit {
    var calls: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { calls.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct ProcessDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
private actor ProcessModel: OllamaChatting {
    var usedTool = false
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        if tools.isEmpty { return OllamaMessage(role: "assistant", content: "Давай представим свидание.") }
        if !usedTool { usedTool = true; return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "top_processes", arguments: ["sort": .string("cpu"), "limit": .integer(3)]))]) }
        return OllamaMessage(role: "assistant", content: "Процессы A, B и C по CPU.")
    }
}
private actor RecordingModel: OllamaChatting {
    let model: any OllamaChatting
    var requests: [[OllamaMessage]] = []
    var schemaCounts: [Int] = []
    init(_ model: any OllamaChatting) { self.model = model }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        requests.append(messages); schemaCounts.append(tools.count)
        return try await model.chat(messages: messages, tools: tools, settings: settings)
    }
}
@main struct ProcessProbe {
    static func main() async {
        do { try await run() } catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    static func run() async throws {
        guard CommandLine.arguments.count == 4, ["24", "25", "33"].contains(CommandLine.arguments[1]), let data = CommandLine.arguments[3].data(using: .utf8), let inputs = try? JSONDecoder().decode([String].self, from: data) else { throw ConversationError.invalidTurn }
        let id = CommandLine.arguments[1], mode = CommandLine.arguments[2], port = SystemFixture(), audit = ProcessAudit()
        let runner = ToolRunner(registry: .builtins, approver: ProcessDeny(), audit: audit)
        let model = RecordingModel(mode == "live" ? try RetryModel() : ProcessModel())
        let loop = ToolLoop(model: model, runner: runner), context = ToolContext(system: port)
        var history = ConversationHistory(), replies: [String] = [], boundary = 0
        for (index, input) in inputs.enumerated() {
            let result = try await loop.run(text: input, history: history, settings: ComparisonProfile.settings(), context: context)
            replies.append(result.reply); try history.append(result.turn)
            if id == "33" && index == 0 { boundary = await audit.calls.count }
        }
        let calls = await audit.calls, requests = await port.requests, messages = await model.requests, schemas = await model.schemaCounts
        let toolOutput = messages.flatMap { $0 }.last(where: { $0.role == "tool" })?.content ?? ""
        let output: ToolValue = .object(["replies": .array(replies.map(ToolValue.string)), "calls": .array(calls.map(ToolValue.string)), "requests": .array(requests.map(ToolValue.string)), "toolOutput": .string(toolOutput), "initialCalls": .integer(boundary), "initialSchemas": .integer(schemas.first ?? 0)])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
