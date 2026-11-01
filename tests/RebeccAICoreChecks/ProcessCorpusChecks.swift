import Foundation
import RebeccAICore

private actor CorpusProcessPort: SystemPort {
    var requests: [(ProcessSort, Int)] = []
    func statistics() async throws -> SystemSnapshot { SystemSnapshot(cpuPercent: nil, memoryUsedBytes: nil, memoryTotalBytes: nil, diskAvailableBytes: nil, diskTotalBytes: nil, batteryPercent: nil, onBattery: nil) }
    func topProcesses(sort: ProcessSort, limit: Int) async throws -> [ProcessSnapshot] {
        requests.append((sort, limit))
        let rows = [ProcessSnapshot(pid: 1, name: "A", cpuPercent: 30, memoryBytes: 3), ProcessSnapshot(pid: 2, name: "B", cpuPercent: 20, memoryBytes: 2), ProcessSnapshot(pid: 3, name: "C", cpuPercent: 10, memoryBytes: 1)]
        return Array(rows.prefix(limit))
    }
}
private actor CorpusProcessModel: OllamaChatting {
    var rounds: [[OllamaMessage]] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        rounds.append(messages)
        if rounds.count == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "top_processes", arguments: ["sort": .string("cpu"), "limit": .integer(3)]))])
        }
        return OllamaMessage(role: "assistant", content: "Вот три процесса по CPU.")
    }
}
private actor CorpusProcessAudit: ToolAudit {
    var names: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { names.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct CorpusProcessDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
func processCorpusChecks() async -> [(String, Bool)] {
    let port = CorpusProcessPort(), model = CorpusProcessModel(), audit = CorpusProcessAudit()
    let runner = ToolRunner(registry: .builtins, approver: CorpusProcessDeny(), audit: audit)
    let result = try? await ToolLoop(model: model, runner: runner).run(text: "Покажи три процесса по CPU", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(system: port))
    let requests = await port.requests, names = await audit.names, messages = await model.rounds
    let response = messages.last?.last(where: { $0.role == "tool" })?.content ?? ""
    let data = response.data(using: .utf8)
    let values = data.flatMap { try? JSONDecoder().decode([ToolValue].self, from: $0) } ?? []
    let cpus = values.compactMap { value -> Double? in
        guard case let .object(fields) = value else { return nil }
        if case let .number(number)? = fields["cpu_percent"] { return number }
        if case let .integer(number)? = fields["cpu_percent"] { return Double(number) }
        return nil
    }
    return [("corpus 24 processes uses read-only CPU limit", result?.reply.contains("процесса") == true && requests.count == 1 && requests.first?.0 == .cpu && requests.first?.1 == 3 && names == ["top_processes"] && cpus == [30,20,10])]
}
