// rebeccai-tool: TasksManageTool
import Foundation

public enum TasksManageTool: Tool {
    public static let definition = ToolDefinition(
        name: "tasks_manage",
        description: "Add, complete, uncomplete or move date-based tasks. Tasks are stored in the configured Obsidian daily note; without Obsidian they use a local store. Use numbers from the current list. Moving keeps the old daily line marked as moved and adds a fresh copy to the target date.",
        fields: [
            ToolField(name: "action", description: "add, complete, uncomplete or move.",
                      type: .string, allowedValues: ["add", "complete", "uncomplete", "move"]),
            ToolField(name: "date", description: "Task date for add/list/complete. Defaults to today.",
                      type: .string, required: false, maxLength: 40),
            ToolField(name: "title", description: "Task title for add.", type: .string,
                      required: false, maxLength: 500),
            ToolField(name: "numbers", description: "Task numbers from the list, e.g. 1,3.",
                      type: .string, required: false, maxLength: 100),
            ToolField(name: "fromDate", description: "Source date for move; defaults to date/today.",
                      type: .string, required: false, maxLength: 40),
            ToolField(name: "toDate", description: "Target date for move.", type: .string,
                      required: false, maxLength: 40),
            ToolField(name: "operationID", description: "Stable id for safe retry of add/move.",
                      type: .string, required: false, maxLength: 80),
        ],
        risk: .write, selectionGroup: .tasks,
        routingKeywords: ["задач", "to-do", "todo", "список задач", "галочк"],
        routingTargetNouns: ["задач"],
        automaticApprovalSources: [.llm], authorityRule: .task,
        ui: ToolUI(title: "Задачи", fieldLabels: [
            "action": "Действие", "date": "Дата", "title": "Название",
            "numbers": "Номера", "fromDate": "С даты", "toDate": "На дату",
            "operationID": "ID операции",
        ])
    )

    public static func normalize(arguments: [String: ToolValue]) -> [String: ToolValue] {
        var values = arguments
        for key in ["action", "date", "title", "numbers", "fromDate", "toDate", "operationID"] {
            if case let .string(raw)? = values[key] {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                values[key] = trimmed.isEmpty ? nil : .string(trimmed)
            }
        }
        return values
    }

    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard let raw = TaskToolSupport.string(arguments, "action"),
              let action = TaskAction(rawValue: raw), action != .list else {
            throw TaskToolError.invalidField("action")
        }
        let preview: String
        switch action {
        case .add:
            preview = "Добавить задачу" + (TaskToolSupport.string(arguments, "title").map { ": \($0)" } ?? "")
        case .complete:
            preview = "Отметить задачи выполненными: \(TaskToolSupport.string(arguments, "numbers") ?? "?")"
        case .uncomplete:
            preview = "Снять отметку с задач: \(TaskToolSupport.string(arguments, "numbers") ?? "?")"
        case .move:
            preview = "Перенести задачи: \(TaskToolSupport.string(arguments, "numbers") ?? "?")"
        case .list:
            throw TaskToolError.invalidField("action")
        }
        return PreparedToolAction(preview: preview) {
            try await run(arguments: arguments, context: context)
        }
    }

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.tasks else { throw TaskToolError.unavailable }
        guard let raw = TaskToolSupport.string(arguments, "action"),
              let action = TaskAction(rawValue: raw), action != .list else {
            throw TaskToolError.invalidField("action")
        }
        let date = TaskToolSupport.string(arguments, "date")
        let operationID = TaskToolSupport.string(arguments, "operationID")
        let fingerprint = TaskToolSupport.fingerprint(action: action, arguments: arguments.values)
        let result: TaskMutationResult
        switch action {
        case .add:
            guard let title = TaskToolSupport.string(arguments, "title") else {
                throw TaskToolError.invalidField("title")
            }
            result = try await service.add(title: title, date: date, obsidian: context.obsidian,
                                           operationID: operationID, fingerprint: fingerprint)
        case .complete:
            result = try await service.setCompleted(date: date,
                                                    numbers: try TaskToolSupport.numbers(arguments),
                                                    completed: true, obsidian: context.obsidian)
        case .uncomplete:
            result = try await service.setCompleted(date: date,
                                                    numbers: try TaskToolSupport.numbers(arguments),
                                                    completed: false, obsidian: context.obsidian)
        case .move:
            let from = TaskToolSupport.string(arguments, "fromDate") ?? date
            guard let to = TaskToolSupport.string(arguments, "toDate") else {
                throw TaskToolError.invalidField("toDate")
            }
            result = try await service.move(numbers: try TaskToolSupport.numbers(arguments),
                                            from: from, to: to, obsidian: context.obsidian,
                                            operationID: operationID, fingerprint: fingerprint)
        case .list:
            throw TaskToolError.invalidField("action")
        }
        return TaskToolSupport.mutationValue(result)
    }
}
