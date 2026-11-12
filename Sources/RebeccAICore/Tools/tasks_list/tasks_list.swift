// rebeccai-tool: TasksListTool
import Foundation

public enum TasksListTool: Tool {
    public static let definition = ToolDefinition(
        name: "tasks_list",
        description: "List date-based tasks. The default date is today. Tasks have numbers for completion in chat; completed and moved tasks are shown with their state. Read-only.",
        fields: [
            ToolField(name: "date", description: "Date: YYYY-MM-DD, DD.MM.YY, today/tomorrow, or a Russian day+month. Defaults to today.",
                      type: .string, required: false, maxLength: 40),
        ],
        risk: .read, selectionGroup: .tasks,
        routingKeywords: ["задач", "to-do", "todo", "список задач", "галочк"],
        routingTargetNouns: ["задач"],
        ui: ToolUI(title: "Список задач", fieldLabels: ["date": "Дата"])
    )

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.tasks else { throw TaskToolError.unavailable }
        let result = try await service.list(date: TaskToolSupport.string(arguments, "date"),
                                            obsidian: context.obsidian)
        return TaskToolSupport.listValue(result)
    }
}
