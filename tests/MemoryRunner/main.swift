import Foundation
import RebeccAICore

actor Approval: ToolApprover {
    var allowed: Bool
    init(_ allowed: Bool) { self.allowed = allowed }
    func approve(_ request: ApprovalRequest) async throws -> Bool { allowed }
}
actor AllowApproval: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { true } }
actor SlowApproval: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool {
        try await Task.sleep(nanoseconds: 100_000_000)
        return true
    }
}
actor ConcurrentApproval: ToolApprover {
    let service: MemoryService
    init(service: MemoryService) { self.service = service }
    func approve(_ request: ApprovalRequest) async throws -> Bool {
        _ = try await service.remember(text: "added during confirmation", kind: .fact, scope: .global)
        return true
    }
}
actor Audit: ToolAudit {
    var entries: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) { entries.append(String(describing: arguments)) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) { entries.append(String(describing: result)) }
}
@main struct MemoryRunnerChecks {
    static func main() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("memory-runner-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = MemoryService(store: MemoryStore(file: root.appendingPathComponent("memory.json")))
        let audit = Audit(), approvals = Approval(false)
        let registry = ToolRegistry([RegisteredTool(MemorySaveTool.self), RegisteredTool(MemoryForgetTool.self), RegisteredTool(MemoryUpdateTool.self), RegisteredTool(MemoryStateTool.self), RegisteredTool(MemoryToggleTool.self), RegisteredTool(MemoryListTool.self), RegisteredTool(MemoryClearTool.self)])
        precondition(registry.diagnostics.isEmpty)
        let runner = ToolRunner(registry: registry, approver: approvals, audit: MemoryAudit(downstream: audit))
        let denied = ToolContext(memory: service)
        do {
            _ = try await runner.invoke(name: "memory_save", arguments: [:], source: .llm, context: denied)
            fatalError("missing user intent accepted")
        } catch ToolRunnerError.unrequestedEffect { print("PASS: absent current user authorization denied") }
        let text = "личный секрет для проверки"
        let requested = ToolContext(memory: service, memoryIntent: .remember(text)).authorizingUserRequest("Запомни \(text)")
        _ = try await runner.invoke(name: "memory_save", arguments: [:], source: .llm, context: requested)
        let saved = try await service.list()
        precondition(saved.records.count == 1 && saved.records[0].text == text)
        print("PASS: explicit save is durable")
        do {
            _ = try await runner.invoke(name: "memory_forget", arguments: [:], source: .llm, context: requested)
            fatalError("intent reused for another operation")
        } catch MemoryToolError.unauthorized { print("PASS: authorization cannot change operation") }
        do {
            _ = try await runner.invoke(name: "memory_list", arguments: [:], source: .llm, context: denied)
            fatalError("unrequested list accepted")
        } catch MemoryToolError.unauthorized { print("PASS: memory list requires explicit request") }
        let update = ToolContext(memory: service, memoryIntent: .change(old: "секрет", new: "новое значение")).authorizingUserRequest("Измени секрет на новое значение")
        _ = try await runner.invoke(name: "memory_update", arguments: [:], source: .llm, context: update)
        let updated = try await service.list()
        precondition(updated.records.count == 1 && updated.records[0].text == "новое значение")
        print("PASS: identified entry updated through runner")
        let clear = ToolContext(memory: service, memoryIntent: .clear, memoryExpectedRevision: updated.revision).authorizingUserRequest("Очисти память", selection: .action)
        do {
            _ = try await runner.invoke(name: "memory_clear", arguments: [:], source: .llm, context: clear)
            fatalError("clear without confirmation accepted")
        } catch ToolRunnerError.denied { print("PASS: clear rejected without confirmation") }
        let retained = try await service.list()
        precondition(retained.records.count == 1)
        let concurrentRunner = ToolRunner(registry: registry, approver: ConcurrentApproval(service: service), audit: MemoryAudit(downstream: audit))
        do {
            _ = try await concurrentRunner.invoke(name: "memory_clear", arguments: [:], source: .llm, context: clear)
            fatalError("clear erased a concurrent save")
        } catch MemoryStoreError.conflict { print("PASS: clear detects changes during confirmation") }
        let afterConflict = try await service.list()
        precondition(afterConflict.records.count == 2)
        let state = try await runner.invoke(name: "memory_state", arguments: [:], source: .userSelection, context: ToolContext(memory: service, memoryIntent: .show))
        guard case let .object(stateFields) = state, case let .integer(stateRevision)? = stateFields["revision"] else { fatalError("invalid state") }
        let toggle = ToolContext(memory: service, memoryIntent: .setEnabled(false, revision: stateRevision))
        _ = try await runner.invoke(name: "memory_toggle", arguments: [:], source: .userSelection, context: toggle)
        let disabled = try await service.list()
        precondition(!disabled.enabled && disabled.records.count == 2)
        let enable = ToolContext(memory: service, memoryIntent: .setEnabled(true, revision: disabled.revision))
        _ = try await runner.invoke(name: "memory_toggle", arguments: [:], source: .userSelection, context: enable)
        print("PASS: management state and toggle use runner without losing data")
        let bridge = MemoryChatBridge(runner: runner, memory: service)
        let answer = try await bridge.respond(text: "Запомни новый факт", hasAttachments: false)
        precondition(answer?.reply == "Запомнила.")
        let bridgeSnapshot = try await service.list()
        precondition(bridgeSnapshot.records.contains { $0.text == "новый факт" })
        let shown = try await bridge.respond(text: "Что ты помнишь?", hasAttachments: false)
        precondition(shown?.reply.contains("новый факт") == true)
        let removed = try await bridge.respond(text: "Забудь новый факт", hasAttachments: false)
        precondition(removed?.reply.contains("Забыла") == true)
        let finalSnapshot = try await service.list()
        precondition(!finalSnapshot.records.contains { $0.text == "новый факт" })
        print("PASS: direct chat bridge saves, lists and forgets actual persisted content")
        let slowRunner = ToolRunner(registry: registry, approver: SlowApproval(), audit: MemoryAudit(downstream: audit), timeoutNanoseconds: 1_000_000)
        do {
            _ = try await MemoryChatBridge(runner: slowRunner, memory: service).respond(text: "Забудь всё", hasAttachments: false)
            fatalError("timeout not reported")
        } catch let error as PartialExecutionError {
            precondition(error.reason.contains("проверь"))
            print("PASS: timed-out action requires checking memory before retry")
        }
        let topical = try await bridge.respond(text: "Запомни по теме Swift: использую SwiftUI", hasAttachments: false)
        precondition(topical?.reply == "Запомнила.")
        let topicalSnapshot = try await service.list()
        precondition(topicalSnapshot.records.contains { $0.text == "использую SwiftUI" && $0.scope == .topic("Swift") })
        let matched = MemoryPrompt.block(snapshot: topicalSnapshot, userText: "Вопрос про Swift")
        let unrelated = MemoryPrompt.block(snapshot: topicalSnapshot, userText: "Вопрос про Kotlin")
        precondition(matched?.contains("использую SwiftUI") == true && unrelated?.contains("использую SwiftUI") != true)
        let clarification = try await bridge.respond(text: "Запомни по теме Swift использую SwiftUI", hasAttachments: false)
        precondition(clarification?.reply.contains("Укажи тему") == true)
        print("PASS: explicitly scoped memory is saved and selected only for its topic")
        let beforeClear = try await service.list()
        let confirmedRunner = ToolRunner(registry: registry, approver: AllowApproval(), audit: MemoryAudit(downstream: audit))
        _ = try await confirmedRunner.invoke(name: "memory_clear", arguments: [:], source: .userSelection,
                                             context: ToolContext(memory: service, memoryIntent: .clear, memoryExpectedRevision: beforeClear.revision))
        let afterClear = try await service.list()
        precondition(afterClear.records.isEmpty)
        print("PASS: confirmed clear removes all records")
        let logs = await audit.entries.joined(separator: " ")
        precondition(!logs.contains(text))
        print("PASS: memory text absent from audit")
    }
}
