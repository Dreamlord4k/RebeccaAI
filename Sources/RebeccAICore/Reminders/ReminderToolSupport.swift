import Foundation

public enum ReminderToolError: Error, LocalizedError, Equatable {
    case unavailable
    case invalidField(String)
    case missingItem
    case invalidAction(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Сервис напоминаний недоступен."
        case .invalidField(let field): "Некорректное поле напоминания: \(field)."
        case .missingItem: "Не указано, какое напоминание изменить."
        case .invalidAction(let action): "Неизвестное действие напоминания: \(action)."
        }
    }
}

public enum ReminderToolSupport {
    public static func string(_ arguments: ToolArguments, _ key: String) -> String? {
        guard case let .string(value)? = arguments.values[key] else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func integer(_ arguments: ToolArguments, _ key: String) -> Int? {
        guard case let .integer(value)? = arguments.values[key] else { return nil }
        return value
    }

    public static func draft(_ arguments: ToolArguments) throws -> ReminderDraft {
        ReminderDraft(
            title: string(arguments, "title"),
            dueAt: string(arguments, "dueAt"),
            dueDate: string(arguments, "dueDate"),
            timeZone: string(arguments, "timeZone")
        )
    }

    public static func fingerprint(action: ReminderAction, arguments: [String: ToolValue]) -> String {
        var normalized = arguments
        normalized.removeValue(forKey: "operationID")
        normalized["action"] = .string(action.rawValue)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(normalized) else { return action.rawValue }
        return String(decoding: data, as: UTF8.self)
    }

    public static func itemValue(_ item: ReminderItem, message: String? = nil) -> ToolValue {
        var fields: [String: ToolValue] = [
            "id": .string(item.id.uuidString),
            "title": .string(item.title),
            "status": .string(item.status.rawValue),
            "dueAt": .string(iso(item.dueAt)),
            "dueLocal": .string(item.isAllDay
                ? (item.allDayDate ?? ReminderDate.localDate(item.dueAt,
                                                             timeZone: TimeZone(identifier: item.timeZoneID) ?? .current))
                : ReminderDate.localDateTime(item.dueAt,
                                             timeZone: TimeZone(identifier: item.timeZoneID) ?? .current)),
            "timeZoneID": .string(item.timeZoneID),
            "isAllDay": .boolean(item.isAllDay),
            "revision": .integer(item.revision),
        ]
        if let allDayDate = item.allDayDate { fields["allDayDate"] = .string(allDayDate) }
        if let cancelledAt = item.cancelledAt { fields["cancelledAt"] = .string(iso(cancelledAt)) }
        if let message { fields["message"] = .string(message) }
        return .object(fields)
    }

    public static func occurrenceValue(_ occurrence: ReminderOccurrence) -> ToolValue {
        .object([
            "id": .string(occurrence.id.uuidString),
            "itemID": .string(occurrence.itemID.uuidString),
            "itemRevision": .integer(occurrence.itemRevision),
            "kind": .string(occurrence.kind.rawValue),
            "fireAt": .string(iso(occurrence.fireAt)),
            "delivery": .string(occurrence.delivery.rawValue),
        ])
    }

    public static func mutationValue(_ result: ReminderMutationResult, message: String,
                                     operationID: String?) -> ToolValue {
        var fields: [String: ToolValue] = [
            "item": itemValue(result.item),
            "occurrences": .array(result.occurrences.map(occurrenceValue)),
            "urgency": .string(result.urgency.rawValue),
            "message": .string(message),
        ]
        if let operationID { fields["operationID"] = .string(operationID) }
        return .object(fields)
    }

    public static func listValue(_ result: ReminderListResult) -> ToolValue {
        .object([
            "items": .array(result.items.map { itemValue($0) }),
            "total": .integer(result.total),
            "message": .string(result.message),
        ])
    }

    public static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
