// rebeccai-tool: MemoryUpdateTool
public enum MemoryUpdateTool: Tool {
    public static let definition = ToolDefinition(name: "memory_update", description: "Update the exact memory identified in the current user request.", fields: [], risk: .write, automaticApprovalSources: [.llm, .userSelection])
    public static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Изменить запись памяти" }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        guard case let .change(old, new) = context.memoryIntent else { throw MemoryToolError.unauthorized }
        let record = try await service.findUnique(text: old)
        let updated = try await service.update(id: record.id, revision: record.revision, text: new, scope: record.scope)
        return .object(["id": .string(updated.id.uuidString), "text": .string(updated.text)])
    }
}
