import Foundation
import RebeccAICore

private actor SimulatedTransport: OllamaTransport {
    let available: Bool
    var count = 0
    init(available: Bool) { self.available = available }
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse {
        count += 1
        if !available { throw URLError(.cannotConnectToHost) }
        try await Task.sleep(for: .milliseconds(20))
        return OllamaHTTPResponse(status: 200, data: Data("{\"done\":true,\"message\":{\"role\":\"assistant\",\"content\":\"Привет!\"}}".utf8))
    }
}
private actor DisabledRunner: ToolInvoking {
    var calls: [String] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue { calls.append(name); throw ToolRunnerError.unknownTool }
}
@main struct AvailabilityProbe {
    static func main() async {
        do { try await run() } catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    static func run() async throws {
        guard CommandLine.arguments.count == 3, ["34", "35"].contains(CommandLine.arguments[1]) else { throw ConversationError.invalidTurn }
        let id = CommandLine.arguments[1], transport = SimulatedTransport(available: id == "35"), runner = DisabledRunner()
        let model = try OllamaClient(transport: transport)
        var reply = "", outcome = "answered"
        do { reply = try await ToolLoop(model: model, runner: runner).run(text: CommandLine.arguments[2], history: ConversationHistory(), settings: ComparisonProfile.settings(), context: ToolContext()).reply }
        catch OllamaError.unavailable { outcome = "unavailable"; reply = OllamaError.unavailable.localizedDescription }
        catch { outcome = "failed"; reply = error.localizedDescription }
        let count = await transport.count, calls = await runner.calls
        let output: ToolValue = .object(["reply": .string(reply), "outcome": .string(outcome), "requests": .integer(count), "calls": .array(calls.map(ToolValue.string))])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
