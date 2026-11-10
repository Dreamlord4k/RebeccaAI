// rebeccai-tool: MemoryListTool
public enum MemoryListTool: Tool {
    public static let definition = ToolDefinition(name: "memory_list", description: "List explicitly saved user memories.", fields: [], risk: .read, selectionGroup: .memory, modelVisible: false)
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        guard case .show = context.memoryIntent else { throw MemoryToolError.unauthorized }
        let snapshot = try await service.list()
        return .array(snapshot.records.map { .object(["id": .string($0.id.uuidString), "text": .string($0.text), "kind": .string($0.kind.rawValue)]) })
    }
}
