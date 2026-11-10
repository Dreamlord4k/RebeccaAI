import Foundation

// rebeccai-tool: MemoryUpdateTool
public enum MemoryUpdateTool: Tool {
    public static let definition = ToolDefinition(name: "memory_update", description: "Update the exact memory identified in the current user request.", fields: [], risk: .write, selectionGroup: .memory, automaticApprovalSources: [.llm, .userSelection], authorityRule: .memory, modelVisible: false)
    public static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Изменить запись памяти" }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        let id: UUID, revision: Int, text: String, scope: MemoryScope
        switch context.memoryIntent {
        case let .change(old, new):
            let record = try await service.findUnique(text: old)
            id = record.id; revision = record.revision; text = new; scope = record.scope
        case let .editRecord(value, expected, updatedText, updatedScope):
            id = value; revision = expected; text = updatedText; scope = updatedScope
        default: throw MemoryToolError.unauthorized
        }
        let updated = try await service.update(id: id, revision: revision, text: text, scope: scope)
        return .object(["id": .string(updated.id.uuidString), "text": .string(updated.text)])
    }
}
