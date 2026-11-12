// rebeccai-tool: RemindersManageTool
import Foundation

public enum RemindersManageTool: Tool {
    public static let definition = ToolDefinition(
        name: "reminders_manage",
        description: "Create, update, cancel or snooze a local reminder. dueAt should be an absolute ISO 8601 value in the named/local zone or a simple relative value such as tomorrow 15:00 / завтра 15:00; the app resolves relative dates. For a date without time use dueDate YYYY-MM-DD without asking for a time; the deadline is the end of that day. Always pass timeZone when the user names a city or zone. If the year is missing, use the current year. Reminders have no completion button. If the month, date or hour is genuinely ambiguous, ask the user.",
        fields: [
            ToolField(name: "action", description: "Operation to perform.",
                      type: .string, allowedValues: ["create", "update", "cancel", "snooze"]),
            ToolField(name: "itemID", description: "Existing reminder id from reminders_list or a confirmed result.",
                      type: .string, required: false, maxLength: 64),
            ToolField(name: "revision", description: "Expected reminder revision for update/cancel.",
                      type: .integer, required: false, minimum: 1),
            ToolField(name: "title", description: "Short reminder title.", type: .string,
                      required: false, maxLength: 300),
            ToolField(name: "dueAt", description: "Timed deadline: ISO 8601 with offset or a simple relative value, e.g. 2026-11-13T15:00:00+05:00 or tomorrow 15:00.",
                      type: .string, required: false, maxLength: 64),
            ToolField(name: "dueDate", description: "Date without time: YYYY-MM-DD. The deadline is the end of that day.",
                      type: .string, required: false, maxLength: 10),
            ToolField(name: "timeZone", description: "IANA timezone such as Europe/Moscow; defaults to local.",
                      type: .string, required: false, maxLength: 64),
            ToolField(name: "snoozeMinutes", description: "Snooze only the nearest notification by 1...10080 minutes; does not move the deadline.",
                      type: .integer, required: false, minimum: 1, maximum: 10_080),
            ToolField(name: "operationID", description: "Stable id for safe retry of the same operation.",
                      type: .string, required: false, maxLength: 80),
        ],
        risk: .write, selectionGroup: .reminders,
        routingKeywords: ["напомн", "напомин", "дедлайн", "срок", "календар"],
        routingTargetNouns: ["напомин", "дедлайн"],
        automaticApprovalSources: [.llm], authorityRule: .reminder,
        ui: ToolUI(title: "Напоминание", fieldLabels: [
            "action": "Действие", "itemID": "ID напоминания", "revision": "Версия",
            "title": "Название", "dueAt": "Срок", "dueDate": "Дата",
            "timeZone": "Часовой пояс", "snoozeMinutes": "Отложить на минут",
            "operationID": "ID операции",
        ])
    )

    public static func normalize(arguments: [String: ToolValue]) -> [String: ToolValue] {
        var values = arguments
        for key in ["action", "itemID", "title", "dueAt", "dueDate", "timeZone", "operationID"] {
            if case let .string(raw)? = values[key] {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                values[key] = trimmed.isEmpty ? nil : .string(trimmed)
            }
        }
        return values
    }

    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        let rawAction = ReminderToolSupport.string(arguments, "action") ?? ""
        guard let action = ReminderAction(rawValue: rawAction) else {
            throw ReminderToolError.invalidField("action")
        }
        let title = ReminderToolSupport.string(arguments, "title")
        let itemID = ReminderToolSupport.string(arguments, "itemID") ?? context.reminderTarget?.itemID.uuidString
        let due = ReminderToolSupport.string(arguments, "dueAt")
            ?? ReminderToolSupport.string(arguments, "dueDate")
        let preview: String
        switch action {
        case .create:
            preview = "Создать напоминание" + (title.map { ": \($0)" } ?? "") + (due.map { " — \($0)" } ?? "")
        case .update:
            preview = "Изменить напоминание" + (itemID.map { " \($0)" } ?? "") + (due.map { " — \($0)" } ?? "")
        case .cancel:
            preview = "Отменить напоминание" + (itemID.map { " \($0)" } ?? "")
        case .snooze:
            let minutes = ReminderToolSupport.integer(arguments, "snoozeMinutes")
            preview = "Отложить уведомление" + (minutes.map { " на \($0) мин" } ?? "")
        case .list:
            throw ReminderToolError.invalidAction(action.rawValue)
        }
        return PreparedToolAction(preview: preview) {
            try await run(arguments: arguments, context: context)
        }
    }

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard let service = context.reminders else { throw ReminderToolError.unavailable }
        guard let rawAction = ReminderToolSupport.string(arguments, "action"),
              let action = ReminderAction(rawValue: rawAction),
              action != .list else {
            throw ReminderToolError.invalidField("action")
        }
        let draft = try ReminderToolSupport.draft(arguments)
        let operationID = ReminderToolSupport.string(arguments, "operationID")
        let fingerprint = ReminderToolSupport.fingerprint(action: action, arguments: arguments.values)
        let rawItemID = ReminderToolSupport.string(arguments, "itemID") ?? context.reminderTarget?.itemID.uuidString
        let itemID = rawItemID.flatMap(UUID.init(uuidString:))
        let revision = ReminderToolSupport.integer(arguments, "revision")
        let result: ReminderMutationResult
        let message: String
        switch action {
        case .create:
            result = try await service.create(draft, operationID: operationID, fingerprint: fingerprint)
            message = "Напоминание создано: \(result.item.title), \(dueText(result.item))."
        case .update:
            guard let itemID else { throw ReminderToolError.missingItem }
            result = try await service.update(itemID: itemID, revision: revision, draft,
                                              operationID: operationID, fingerprint: fingerprint)
            message = "Напоминание обновлено: \(result.item.title), \(dueText(result.item))."
        case .cancel:
            guard let itemID else { throw ReminderToolError.missingItem }
            result = try await service.cancel(itemID: itemID, revision: revision,
                                              operationID: operationID, fingerprint: fingerprint)
            message = "Напоминание отменено: \(result.item.title)."
        case .snooze:
            guard let itemID else { throw ReminderToolError.missingItem }
            guard let minutes = ReminderToolSupport.integer(arguments, "snoozeMinutes") else {
                throw ReminderToolError.invalidField("snoozeMinutes")
            }
            result = try await service.snooze(itemID: itemID, minutes: minutes,
                                              operationID: operationID, fingerprint: fingerprint)
            let fire = result.occurrences.first.map { occurrenceText($0) } ?? "новое время"
            message = "Уведомление отложено до \(fire); срок \(dueText(result.item)) не изменён."
        case .list:
            throw ReminderToolError.invalidAction(action.rawValue)
        }
        return ReminderToolSupport.mutationValue(result, message: message, operationID: operationID)
    }

    private static func dueText(_ item: ReminderItem) -> String {
        let zone = TimeZone(identifier: item.timeZoneID) ?? .current
        if item.isAllDay, let date = item.allDayDate { return "\(date), \(item.timeZoneID)" }
        return "\(ReminderDate.localDateTime(item.dueAt, timeZone: zone)), \(item.timeZoneID)"
    }

    private static func occurrenceText(_ occurrence: ReminderOccurrence) -> String {
        let zone = TimeZone.current
        return ReminderDate.localDateTime(occurrence.fireAt, timeZone: zone)
    }
}
