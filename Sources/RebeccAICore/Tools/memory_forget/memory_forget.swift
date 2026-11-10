import Foundation

// rebeccai-tool: MemoryForgetTool
public enum MemoryForgetTool: Tool {
    public static let definition = ToolDefinition(name: "memory_forget", description: "Forget the exact record requested by the user.", fields: [], risk: .write, selectionGroup: .memory, automaticApprovalSources: [.llm, .userSelection], authorityRule: .memory, modelVisible: false)
    public static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Удалить запись из памяти" }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        let id: UUID, revision: Int
        switch context.memoryIntent {
        case let .forget(text):
            let record = try await service.findUnique(text: text)
            id = record.id; revision = record.revision
        case let .forgetRecord(value, expected): id = value; revision = expected
        default: throw MemoryToolError.unauthorized
        }
        try await service.forget(id: id, revision: revision)
        return .object(["id": .string(id.uuidString)])
    }
}
