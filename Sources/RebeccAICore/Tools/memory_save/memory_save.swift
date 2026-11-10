// rebeccai-tool: MemorySaveTool
public enum MemorySaveTool: Tool {
    public static let definition = ToolDefinition(name: "memory_save", description: "Save the exact current user request as an explicit memory.", fields: [], risk: .write, selectionGroup: .memory, automaticApprovalSources: [.llm, .userSelection], authorityRule: .memory, modelVisible: false)
    public static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Сохранить запись в памяти" }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.memory else { throw MemoryToolError.unavailable }
        let text: String, kind: MemoryKind, scope: MemoryScope
        switch context.memoryIntent {
        case .remember(let value): text = value; kind = .fact; scope = .global
        case .rememberPreference(let value): text = value; kind = .preference; scope = .global
        case let .rememberTopic(topic, value): text = value; kind = .fact; scope = .topic(topic)
        case .address(let value): text = value; kind = .address; scope = .global
        default: throw MemoryToolError.unauthorized
        }
        let record = try await service.remember(text: text, kind: kind, scope: scope)
        return .object(["id": .string(record.id.uuidString), "text": .string(record.text)])
    }
}
