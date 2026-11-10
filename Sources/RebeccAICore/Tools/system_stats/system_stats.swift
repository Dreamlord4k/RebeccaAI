// rebeccai-tool: SystemStatsTool
public enum SystemStatsTool: Tool {
    public static let definition = ToolDefinition(name: "system_stats", description: "Read CPU, memory, disk and battery status.",
        fields: [], risk: .read, selectionGroup: .system, routingKeywords: ["процесс", "нагруз", "памят", "оперативн", "cpu", "ram", "батаре", "заряд", "аккумулятор", "диск", "свободн"], ui: ToolUI(title: "Состояние системы"))
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let system = context.system else { throw SystemPortError.unavailable }
        return try await system.statistics().value
    }
}
