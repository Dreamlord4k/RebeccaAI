// rebeccai-tool: MemoryClearTool
public enum MemoryClearTool: Tool {
    public static let definition = ToolDefinition(name: "memory_clear", description: "Clear all user memory after confirmation.", fields: [], risk: .write, selectionGroup: .memory, authorityRule: .memory, modelVisible: false)
    public static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? {
        guard case .clear = context.memoryIntent, context.memoryExpectedRevision != nil else { throw MemoryToolError.unauthorized }
        return "Удалить все записи памяти? Текст старой переписки останется."
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        guard case .clear = context.memoryIntent else { throw MemoryToolError.unauthorized }
        guard let revision = context.memoryExpectedRevision else { throw MemoryToolError.unauthorized }
        try await service.clear(revision: revision, confirmed: true)
        return .null
    }
}
