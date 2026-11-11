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

    public static func action(_ arguments: ToolArguments) throws -> ReminderAction {
        guard let raw = string(arguments, "action"), let action = ReminderAction(rawValue: raw) else {
            throw ReminderToolError.invalidField("action")
        }
        return action
    }

    public static func draft(_ arguments: ToolArguments) throws -> ReminderDraft {
        let kind: ReminderKind?
        if let raw = string(arguments, "kind") {
            guard let value = ReminderKind(rawValue: raw) else {
                throw ReminderToolError.invalidField("kind")
            }
            kind = value
        } else {
            kind = nil
        }
        return ReminderDraft(
            title: string(arguments, "title"),
            kind: kind,
            dueAt: string(arguments, "dueAt"),
            dueDate: string(arguments, "dueDate"),
            timeZone: string(arguments, "timeZone"),
            reminderTime: string(arguments, "reminderTime"),
            reminderOffsetMinutes: integer(arguments, "reminderOffsetMinutes")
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
            "kind": .string(item.kind.rawValue),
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
        if let completedAt = item.completedAt { fields["completedAt"] = .string(iso(completedAt)) }
        if let cancelledAt = item.cancelledAt { fields["cancelledAt"] = .string(iso(cancelledAt)) }
        if let message { fields["message"] = .string(message) }
        return .object(fields)
    }

    public static func occurrenceValue(_ occurrence: ReminderOccurrence) -> ToolValue {
        .object([
            "id": .string(occurrence.id.uuidString),
            "itemID": .string(occurrence.itemID.uuidString),
            "itemRevision": .integer(occurrence.itemRevision),
            "fireAt": .string(iso(occurrence.fireAt)),
            "delivery": .string(occurrence.delivery.rawValue),
        ])
    }

    public static func mutationValue(_ result: ReminderMutationResult, message: String,
                                     operationID: String?) -> ToolValue {
        var fields: [String: ToolValue] = [
            "item": itemValue(result.item),
            "message": .string(message),
        ]
        if let occurrence = result.occurrence { fields["occurrence"] = occurrenceValue(occurrence) }
        if let operationID { fields["operationID"] = .string(operationID) }
        return .object(fields)
    }

    public static func listValue(_ result: ReminderListResult) -> ToolValue {
        let visible = result.items.map { itemValue($0) }
        let message: String
        if result.total == 0 {
            message = result.scope == .upcoming
                ? "Ближайших дедлайнов нет. Диапазон: \(result.rangeText)."
                : "В архиве ничего нет."
        } else {
            message = "\(result.scope == .upcoming ? "Ближайшие" : "Архив"): "
                + "\(result.items.count) из \(result.total). Диапазон: \(result.rangeText)."
        }
        return .object([
            "items": .array(visible),
            "total": .integer(result.total),
            "range": .string(result.rangeText),
            "scope": .string(result.scope.rawValue),
            "message": .string(message),
        ])
    }

    public static func rangeBound(_ raw: String?, upper: Bool) throws -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let zone = TimeZone.current
        if ReminderDate.validDay(raw) {
            return upper ? try ReminderDate.endOfDay(raw, timeZone: zone)
                : try ReminderDate.startOfDay(raw, timeZone: zone)
        }
        return try ReminderDate.timed(raw, timeZone: zone)
    }

    public static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
