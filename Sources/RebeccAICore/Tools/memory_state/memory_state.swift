// rebeccai-tool: MemoryStateTool
public enum MemoryStateTool: Tool {
    public static let definition = ToolDefinition(name: "memory_state", description: "Read local memory state for explicit management.", fields: [], risk: .read, selectionGroup: .memory, modelVisible: false)
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        guard case .show = context.memoryIntent else { throw MemoryToolError.unauthorized }
        let snapshot = try await service.list()
        return .object([
            "enabled": .boolean(snapshot.enabled), "revision": .integer(snapshot.revision),
            "records": .array(snapshot.records.map { record in
                let topic: ToolValue
                switch record.scope { case .global: topic = .null; case let .topic(value): topic = .string(value) }
                return .object(["id": .string(record.id.uuidString), "text": .string(record.text),
                                "kind": .string(record.kind.rawValue), "revision": .integer(record.revision), "topic": topic])
            })
        ])
    }
}
