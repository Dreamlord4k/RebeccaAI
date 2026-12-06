import Foundation
import Combine
import RebeccAICore

actor DenyApproval: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
actor SilentAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
@MainActor final class ToolServices {
    let tasks = TaskService(store: TaskStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("rebeccai-test-tasks-\(UUID().uuidString).json")))

    let service: MemoryService
    let runner: ToolRunner
    init(file: URL) {
        service = MemoryService(store: MemoryStore(file: file))
        let registry = ToolRegistry([RegisteredTool(MemoryStateTool.self), RegisteredTool(MemoryToggleTool.self), RegisteredTool(MemoryUpdateTool.self), RegisteredTool(MemoryForgetTool.self), RegisteredTool(MemoryClearTool.self)])
        runner = ToolRunner(registry: registry, approver: DenyApproval(), audit: SilentAudit())
    }
    func manageMemory(_ intent: MemoryIntent, revision: Int? = nil) async throws -> ToolValue {
        let name: String
        switch intent {
        case .show: name = "memory_state"
        case .editRecord: name = "memory_update"
        case .forgetRecord: name = "memory_forget"
        case .setEnabled: name = "memory_toggle"
        case .clear: name = "memory_clear"
        default: throw MemoryToolError.unauthorized
        }
        return try await runner.invoke(name: name, arguments: [:], source: .userSelection,
                                       context: ToolContext(memory: service, memoryIntent: intent, memoryExpectedRevision: revision))
    }
}
@main struct MemoryManagementChecks {
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("memory-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let tools = ToolServices(file: root.appendingPathComponent("memory.json"))
        let model = MemoryManagementModel(tools: tools)
        precondition(!model.hasLoaded,"unknown memory must not look loaded")
        await model.load()
        precondition(model.hasLoaded)
        precondition(model.entries.isEmpty && model.error.isEmpty && model.enabled)
        _ = try await tools.service.remember(text: "чай", kind: .preference, scope: .global)
        await model.load()
        let record = model.entries[0]
        await model.perform(.editRecord(id: record.id, revision: record.revision, text: "кофе", scope: record.scope))
        precondition(model.entries.first?.text == "кофе")
        await model.perform(.setEnabled(false, revision: model.revision))
        precondition(!model.enabled && model.entries.count == 1)
        await model.perform(.clear)
        precondition(model.entries.count == 1 && model.notice.contains("отменено"))
        let updated = model.entries[0]
        await model.perform(.forgetRecord(id: updated.id, revision: updated.revision))
        precondition(model.entries.isEmpty && model.notice.contains("старой переписки"))
        let concurrent = try await tools.service.remember(text: "один", kind: .fact, scope: .global)
        await model.load()
        _ = try await tools.service.update(id: concurrent.id, revision: concurrent.revision, text: "два", scope: .global)
        await model.perform(.editRecord(id: concurrent.id, revision: concurrent.revision, text: "три", scope: .global))
        precondition(model.error.contains("изменилась"))
        let latest = try await tools.service.list()
        precondition(latest.records.first?.text == "два")
        await model.load()
        precondition(model.error.isEmpty && model.entries.first?.text == "два")
        print("PASS: conflict is visible and reload preserves concurrent edit")
        print("PASS: memory management loads, edits, disables, rejects clear and forgets through runner")
        let corruptFile = root.appendingPathComponent("corrupt-management.json")
        let damaged = Data("{broken".utf8)
        try damaged.write(to: corruptFile)
        let corruptModel = MemoryManagementModel(tools: ToolServices(file: corruptFile))
        await corruptModel.load()
        precondition(!corruptModel.hasLoaded)
        precondition(corruptModel.error.contains("Не удалось открыть память"),
                     "management must show corrupt memory")
        let afterCorruption = try Data(contentsOf: corruptFile)
        precondition(afterCorruption == damaged, "management must not rewrite corrupt memory")
        print("PASS: management shows corrupt memory without rewriting it")
    }
}
