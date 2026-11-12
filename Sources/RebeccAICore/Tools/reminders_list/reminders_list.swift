// rebeccai-tool: RemindersListTool
import Foundation

public enum RemindersListTool: Tool {
    public static let definition = ToolDefinition(
        name: "reminders_list",
        description: "List local deadlines and reminders. Default is active items in the next 14 calendar days sorted by due time; scope=archive shows overdue, completed and cancelled items. Read-only.",
        fields: [
            ToolField(name: "scope", description: "upcoming (active, next 14 days) or archive (overdue/completed/cancelled).",
                      type: .string, required: false, allowedValues: ReminderListScope.allCases.map(\.rawValue)),
            ToolField(name: "from", description: "Optional range start: YYYY-MM-DD or ISO 8601 date-time.",
                      type: .string, required: false, maxLength: 40),
            ToolField(name: "to", description: "Optional range end: YYYY-MM-DD or ISO 8601 date-time.",
                      type: .string, required: false, maxLength: 40),
            ToolField(name: "limit", description: "Maximum items to return (1...50).", type: .integer,
                      required: false, minimum: 1, maximum: 50),
        ],
        risk: .read, selectionGroup: .reminders,
        routingKeywords: ["напомн", "напомин", "дедлайн", "срок", "встреч", "событи", "календар", "архив", "просроч"],
        routingTargetNouns: ["напомин", "дедлайн"],
        ui: ToolUI(title: "Список напоминаний", fieldLabels: [
            "scope": "Область", "from": "С даты", "to": "По дату", "limit": "Лимит",
        ])
    )

    public static func normalize(arguments: [String: ToolValue]) -> [String: ToolValue] {
        var values = arguments
        for key in ["scope", "from", "to"] {
            if case let .string(raw)? = values[key] {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                values[key] = trimmed.isEmpty ? nil : .string(trimmed)
            }
        }
        return values
    }

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.reminders else { throw ReminderToolError.unavailable }
        let rawScope = ReminderToolSupport.string(arguments, "scope") ?? ReminderListScope.upcoming.rawValue
        guard let scope = ReminderListScope(rawValue: rawScope) else {
            throw ReminderToolError.invalidField("scope")
        }
        let from = try ReminderToolSupport.rangeBound(ReminderToolSupport.string(arguments, "from"), upper: false)
        let to = try ReminderToolSupport.rangeBound(ReminderToolSupport.string(arguments, "to"), upper: true)
        let result = try await service.list(scope: scope, from: from, to: to,
                                            limit: ReminderToolSupport.integer(arguments, "limit") ?? 20)
        return ReminderToolSupport.listValue(result)
    }
}
