// rebeccai-tool: MemoryToggleTool
public enum MemoryToggleTool: Tool {
    public static let definition = ToolDefinition(name: "memory_toggle", description: "Enable or disable using saved memories.", fields: [], risk: .write, selectionGroup: .memory, automaticApprovalSources: [.userSelection], authorityRule: .memory, modelVisible: false)
    public static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Изменить использование памяти" }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        guard case let .setEnabled(enabled, revision) = context.memoryIntent else { throw MemoryToolError.unauthorized }
        try await service.setEnabled(enabled, revision: revision)
        return .null
    }
}
