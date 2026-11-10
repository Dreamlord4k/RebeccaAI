import Foundation
import RebeccAICore

actor Counter {
    var value = 0
    func increment() { value += 1 }
    func read() -> Int { value }
}
actor Events {
    var started = 0
    var finished = 0
    func add(_ event: ChatToolEvent) {
        switch event {
        case .started: started += 1
        case .finished: finished += 1
        }
    }
    func counts() -> (Int, Int) { (started, finished) }
}
enum FakeError: Error { case afterWrite }
struct FakeWrite: Tool {
    static let counter = Counter()
    static let definition = ToolDefinition(name: "fake_write", description: "Test write", fields: [], risk: .write,
                                           automaticApprovalSources: [.llm])
    static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Test write" }
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        await counter.increment()
        throw FakeError.afterWrite
    }
}
struct Approval: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { true } }
struct Audit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

@main struct Check {
    static func main() async throws {
        let events = Events()
        let runner = ToolRunner(registry: ToolRegistry([RegisteredTool(FakeWrite.self)]), approver: Approval(), audit: Audit())
        let reported = ReportedToolRunner(runner: runner) { await events.add($0) }
        do { _ = try await reported.invoke(name: "fake_write", arguments: [:], source: .llm,
                                           context: ToolContext().authorizingUserRequest("Сделай действие")); preconditionFailure("failure swallowed") }
        catch FakeError.afterWrite {}
        let writes = await FakeWrite.counter.read()
        let counts = await events.counts()
        precondition(writes == 1 && counts.0 == 1 && counts.1 == 1, "side effect was repeated or events lost")
        print("PASS: partial write is reported once and not retried")
    }
}
