// rebeccai-tool: RemindersListTool
import Foundation

public enum RemindersListTool: Tool {
    public static let definition = ToolDefinition(
        name: "reminders_list",
        description: "List upcoming local reminders with their absolute due date/time and timezone. Reminders have no completion action; after the deadline they disappear from this list.",
        fields: [
            ToolField(name: "limit", description: "Maximum items to return (1...50).", type: .integer,
                      required: false, minimum: 1, maximum: 50),
        ],
        risk: .read, selectionGroup: .reminders,
        routingKeywords: ["напомн", "напомин", "дедлайн", "срок", "календар"],
        routingTargetNouns: ["напомин", "дедлайн"],
        ui: ToolUI(title: "Список напоминаний", fieldLabels: ["limit": "Лимит"])
    )

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.reminders else { throw ReminderToolError.unavailable }
        let result = try await service.list(limit: ReminderToolSupport.integer(arguments, "limit") ?? 20)
        return ReminderToolSupport.listValue(result)
    }
}
