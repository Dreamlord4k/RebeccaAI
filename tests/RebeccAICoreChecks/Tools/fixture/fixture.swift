// rebeccai-tool: FixtureTool
import RebeccAICore

enum FixtureTool: Tool {
    static let definition = ToolDefinition(
        name: "fixture", description: "Echo a bounded count.",
        fields: [ToolField(name: "count", description: "Number to echo.", type: .integer, minimum: 1, maximum: 5)],
        risk: .read, ui: ToolUI(title: "Проверка", fieldLabels: ["count": "Количество"])
    )

    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        arguments.values["count"] ?? .null
    }
}
