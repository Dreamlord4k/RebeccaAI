import Foundation
import RebeccAICore

actor RejectApproval: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
actor NoAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
@main struct MemoryAddressChecks {
    static func main() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("address-check-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MemoryStore(file: root.appendingPathComponent("memory.json"))
        let service = MemoryService(store: store)
        let runner = ToolRunner(registry: ToolRegistry([RegisteredTool(MemorySaveTool.self)]), approver: RejectApproval(), audit: NoAudit())
        let bridge = MemoryChatBridge(runner: runner, memory: service)
        _ = try await bridge.respond(text: "Называй меня Сэм", hasAttachments: false)
        _ = try await bridge.respond(text: "Называй меня Алекс", hasAttachments: false)
        let chosen = try await service.resolvedAddress()
        guard chosen == "Алекс" else { fatalError("expected Алекс after direct change, got \(String(describing: chosen))") }
        let snapshot = try await service.list()
        precondition(Set(snapshot.records.map(\.text)) == Set(["Сэм", "Алекс"]))
        let prompt = MemoryPrompt.block(snapshot: snapshot, userText: "Привет")!
        precondition(prompt.contains("Алекс") && !prompt.contains("Сэм"))
        _ = try await bridge.respond(text: "Называй меня Алекс", hasAttachments: false)
        let unchanged = try await service.list()
        precondition(unchanged.revision == snapshot.revision, "repeating the selected address must be idempotent")
        _ = try await bridge.respond(text: "Называй меня Сэм", hasAttachments: false)
        let reselected = try await service.resolvedAddress()
        precondition(reselected == "Сэм")
        let current = try await service.list()
        precondition(current.records.count == 2)
        let secondPrompt = MemoryPrompt.block(snapshot: current, userText: "Привет")!
        precondition(secondPrompt.contains("Сэм") && !secondPrompt.contains("Алекс"))
        let reopened = try await MemoryService(store: MemoryStore(file: root.appendingPathComponent("memory.json"))).resolvedAddress()
        precondition(reopened == "Сэм")
        print("PASS: current address changes and existing alternatives remain available")
    }
}
