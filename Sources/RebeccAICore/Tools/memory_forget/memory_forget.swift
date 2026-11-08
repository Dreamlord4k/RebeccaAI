// rebeccai-tool: MemoryForgetTool
public enum MemoryForgetTool: Tool {
    public static let definition = ToolDefinition(name: "memory_forget", description: "Forget the exact record requested by the user.", fields: [], risk: .write, automaticApprovalSources: [.llm, .userSelection])
    public static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Удалить запись из памяти" }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        guard case let .forget(text) = context.memoryIntent else { throw MemoryToolError.unauthorized }
        let record = try await service.findUnique(text: text)
        try await service.forget(id: record.id, revision: record.revision)
        return .object(["id": .string(record.id.uuidString)])
    }
}
