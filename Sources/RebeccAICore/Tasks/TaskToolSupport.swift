import Foundation

public enum TaskToolError: Error, LocalizedError, Equatable {
    case unavailable
    case invalidField(String)
    case invalidNumbers

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Сервис задач недоступен."
        case .invalidField(let field): "Некорректное поле задачи: \(field)."
        case .invalidNumbers: "Укажи номера задач, например 1,3."
        }
    }
}

public enum TaskToolSupport {
    public static func string(_ arguments: ToolArguments, _ key: String) -> String? {
        guard case let .string(value)? = arguments.values[key] else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func numbers(_ arguments: ToolArguments) throws -> [Int] {
        guard let raw = string(arguments, "numbers") else { throw TaskToolError.invalidNumbers }
        let parts = raw.split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
        let values = parts.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard !values.isEmpty, values.count == parts.count, values.allSatisfy({ $0 > 0 }) else {
            throw TaskToolError.invalidNumbers
        }
        return values
    }

    public static func fingerprint(action: TaskAction, arguments: [String: ToolValue]) -> String {
        var normalized = arguments
        normalized.removeValue(forKey: "operationID")
        normalized["action"] = .string(action.rawValue)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(normalized) else { return action.rawValue }
        return String(decoding: data, as: UTF8.self)
    }

    public static func taskValue(_ task: TaskItem) -> ToolValue {
        var fields: [String: ToolValue] = [
            "number": .integer(task.order),
            "id": .string(task.id),
            "title": .string(task.title),
            "date": .string(task.date),
            "completed": .boolean(task.isCompleted),
            "moved": .boolean(task.isMoved),
            "source": .string(task.source.rawValue),
        ]
        if let line = task.lineNumber { fields["line"] = .integer(line + 1) }
        return .object(fields)
    }

    public static func listValue(_ result: TaskListResult) -> ToolValue {
        .object([
            "date": .string(result.date),
            "dateLabel": .string(TaskDate.display(result.date)),
            "source": .string(result.source.rawValue),
            "tasks": .array(result.tasks.map(taskValue)),
            "message": .string(result.message),
        ])
    }

    public static func mutationValue(_ result: TaskMutationResult) -> ToolValue {
        .object([
            "date": .string(result.date),
            "dateLabel": .string(TaskDate.display(result.date)),
            "source": .string(result.source.rawValue),
            "tasks": .array(result.tasks.map(taskValue)),
            "message": .string(result.message),
        ])
    }
}
