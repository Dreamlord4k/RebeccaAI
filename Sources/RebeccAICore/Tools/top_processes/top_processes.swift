// rebeccai-tool: TopProcessesTool
public enum TopProcessesTool: Tool {
    public static let definition = ToolDefinition(name: "top_processes", description: "List processes sorted by CPU or memory.",
        fields: [
            ToolField(name: "sort", description: "Sort by cpu or memory; default cpu.", type: .string, required: false,
                      allowedValues: ["cpu", "memory"]),
            ToolField(name: "limit", description: "Maximum number of processes; default 10.", type: .integer,
                      required: false, minimum: 1, maximum: 50),
        ], risk: .read, selectionGroup: .system, routingKeywords: ["процесс", "нагруз", "памят", "cpu", "ram", "батаре", "диск"], ui: ToolUI(title: "Топ процессов", fieldLabels: ["sort": "Сортировка: cpu или memory", "limit": "Количество (1–50)"]))
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let system = context.system else { throw SystemPortError.unavailable }
        let sort: ProcessSort
        if case let .string(value)? = arguments.values["sort"] { sort = ProcessSort(rawValue: value) ?? .cpu }
        else { sort = .cpu }
        let limit: Int
        if case let .integer(value)? = arguments.values["limit"] { limit = value } else { limit = 10 }
        return .array(try await system.topProcesses(sort: sort, limit: limit).map(\.value))
    }
}
