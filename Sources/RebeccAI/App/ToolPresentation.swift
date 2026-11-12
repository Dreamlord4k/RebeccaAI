import Foundation
import RebeccAICore

/// Converts a tool result/error into the short, user-facing line shown in chat.
/// Exact commands, arguments, paths and raw results stay in the tool audit.
enum ToolPresentation {
    static func result(name: String, arguments: [String: ToolValue], value: ToolValue) -> PresentationResult {
        let fields = object(value) ?? [:]
        let path = string(arguments["path"]) ?? string(fields["path"])
        let fileName = path.map(displayName)

        switch name {
        case "open_app_named", "open_app_choice", "open_app":
            let app = string(fields["name"]) ?? string(arguments["name"]) ?? "приложение"
            if let status = string(fields["status"]), status == "active" {
                return PresentationResult(summary: "Приложение \(app) запущено и активно.")
            }
            return PresentationResult(summary: "Приложение \(app) запущено; активность не подтверждена.")
        case "open_site", "open_url":
            let address = string(arguments["url"]) ?? string(arguments["name"])
            let link = address.flatMap(urlLink)
            return PresentationResult(summary: "Ссылка передана браузеру; загрузка страницы не проверена.",
                                      links: link.map { [$0] } ?? [])
        case "youtube_search":
            return PresentationResult(summary: "Поиск открыт в браузере; загрузка страницы не проверена.")
        case "open_file":
            return PresentationResult(summary: fileName.map { "Файл открыт: \($0)." } ?? "Файл открыт.",
                                      links: path.flatMap(fileLink).map { [$0] } ?? [])
        case "reveal_in_finder":
            return PresentationResult(summary: fileName.map { "Показано в Finder: \($0)." } ?? "Показано в Finder.",
                                      links: path.flatMap(fileLink).map { [$0] } ?? [])
        case "find_files":
            let paths = array(fields["paths"]).compactMap(string)
            if paths.isEmpty { return PresentationResult(summary: "Ничего не найдено.") }
            let links = paths.prefix(3).compactMap(fileLink)
            let suffix = fields["truncated"] == .boolean(true) ? " Показаны не все результаты." : ""
            return PresentationResult(summary: "Найдено файлов: \(paths.count).\(suffix)", links: links)
        case "read_text":
            return PresentationResult(summary: fileName.map { "Файл прочитан: \($0)." } ?? "Файл прочитан.",
                                      links: path.flatMap(fileLink).map { [$0] } ?? [],
                                      detail: "Содержимое передано модели; полный текст — в журнале.")
        case "write_text", "write_txt":
            let appended = arguments["append"] == .boolean(true)
            let verb = appended ? "Текст добавлен" : "Файл записан"
            return PresentationResult(summary: fileName.map { "\(verb): \($0)." } ?? "\(verb).",
                                      links: path.flatMap(fileLink).map { [$0] } ?? [])
        case "create_directory":
            return PresentationResult(summary: fileName.map { "Папка создана: \($0)." } ?? "Папка создана.",
                                      links: path.flatMap(fileLink).map { [$0] } ?? [])
        case "daily_note":
            let relative = string(fields["relativePath"]) ?? path.map(displayName) ?? "daily-заметка"
            let created = fields["created"] != .boolean(false)
            let summary = created ? "Daily-заметка создана: \(relative)." : "Daily-заметка уже существует: \(relative)."
            return PresentationResult(summary: summary, links: path.flatMap(fileLink).map { [$0] } ?? [])
        case "run_shell":
            let code = integer(fields["exitCode"]) ?? 0
            let truncated = fields["truncated"] == .boolean(true)
            return PresentationResult(
                summary: code == 0 ? "Команда выполнена." : "Команда завершилась с кодом \(code).",
                outcome: code == 0 ? .success : .failed,
                detail: truncated ? "Вывод команды усечён; подробности — в журнале." : "Точная команда и вывод — в журнале."
            )
        case "system_stats":
            return PresentationResult(summary: ToolResultText.render(name: name, value: value),
                                      detail: "Подробности — в журнале.")
        case "top_processes":
            return PresentationResult(summary: ToolResultText.render(name: name, value: value))
        case "obsidian_open":
            let note = string(arguments["file"]).map(displayName) ?? "заметка"
            return PresentationResult(summary: "Заметка открыта: \(note).")
        case "memory_clear":
            return PresentationResult(summary: "Память очищена.")
        case "memory_save", "memory_update", "memory_forget", "memory_toggle":
            return PresentationResult(summary: "Память обновлена.")
        case "memory_list", "memory_state":
            return PresentationResult(summary: "Состояние памяти обновлено.")
        case "reminders_list", "reminders_manage":
            return PresentationResult(summary: string(fields["message"]) ?? "Напоминания обновлены.")
        case "tasks_list", "tasks_manage":
            return PresentationResult(summary: string(fields["message"]) ?? "Задачи обновлены.")
        default:
            return PresentationResult(summary: "Действие выполнено.")
        }
    }

    static func failure(name: String, arguments: [String: ToolValue], error: Error) -> PresentationResult {
        if let reminder = error as? ReminderServiceError {
            return PresentationResult(summary: reminder.localizedDescription, outcome: .failed)
        }
        if let task = error as? TaskServiceError {
            return PresentationResult(summary: task.localizedDescription, outcome: .failed)
        }
        if let date = error as? ReminderDateError {
            return PresentationResult(summary: date.localizedDescription, outcome: .needsClarification)
        }
        if let tool = error as? ReminderToolError {
            return PresentationResult(summary: tool.localizedDescription, outcome: .failed)
        }
        if let partial = error as? PartialExecutionError {
            return PresentationResult(
                summary: partial.cancelled ? "Запрос отменён; часть действий могла выполниться."
                                           : "Запрос остановлен; часть действий могла выполниться.",
                outcome: partial.cancelled ? .declined : .partial,
                detail: "Проверьте журнал перед повтором."
            )
        }
        if error is PartialChoiceError {
            return PresentationResult(summary: "Часть действий уже выполнена; нужно выбрать цель.",
                                      outcome: .needsClarification)
        }
        if let runner = error as? ToolRunnerError {
            switch runner {
            case .denied:
                return PresentationResult(summary: "Действие отменено.", outcome: .declined,
                                          detail: "Точные параметры — в журнале.")
            case .timeout:
                return PresentationResult(summary: "Время ожидания истекло; действие могло частично выполниться.",
                                          outcome: .failed, detail: "Проверьте журнал перед повтором.")
            case .queueFull, .busy:
                return PresentationResult(summary: "Действие не запущено: предыдущее ещё выполняется.",
                                          outcome: .failed)
            case .unrequestedWrite:
                return PresentationResult(summary: "Запись не разрешена текущим запросом.", outcome: .failed)
            default:
                return PresentationResult(summary: "Действие не выполнено.", outcome: .failed,
                                          detail: "Подробности — в журнале.")
            }
        }
        if let loop = error as? ToolLoopError {
            switch loop {
            case .declined:
                return PresentationResult(summary: "Действие отменено.", outcome: .declined)
            case .unverifiedTarget:
                return PresentationResult(summary: "Не удалось определить цель; уточните запрос.",
                                          outcome: .needsClarification)
            case .missingParent:
                return PresentationResult(summary: "Родительская папка отсутствует; уточните путь.",
                                          outcome: .needsClarification)
            case .invalidModelReply:
                return PresentationResult(summary: "Модель вернула пустой или некорректный ответ.",
                                          outcome: .failed)
            case .repeatedDialogueExample:
                return PresentationResult(summary: "Не удалось сформулировать ответ; попробуйте ещё раз.",
                                          outcome: .failed)
            default:
                return PresentationResult(summary: "Действие остановлено.", outcome: .failed,
                                          detail: "Подробности — в журнале.")
            }
        }
        if error is CancellationError {
            return PresentationResult(summary: "Действие отменено.", outcome: .declined)
        }
        return PresentationResult(summary: "Действие не выполнено.", outcome: .failed,
                                  detail: "Подробности — в журнале.")
    }

    private static func object(_ value: ToolValue) -> [String: ToolValue]? {
        if case let .object(fields) = value { return fields }
        return nil
    }

    private static func string(_ value: ToolValue?) -> String? {
        if case let .string(text)? = value { return text }
        return nil
    }

    private static func integer(_ value: ToolValue?) -> Int? {
        if case let .integer(number)? = value { return number }
        return nil
    }

    private static func array(_ value: ToolValue?) -> [ToolValue] {
        if case let .array(items)? = value { return items }
        return []
    }

    private static func displayName(_ path: String) -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? path : name
    }

    private static func fileLink(_ path: String) -> PresentationResult.Link? {
        guard !path.isEmpty else { return nil }
        return PresentationResult.Link(kind: .file, title: displayName(path), address: path)
    }

    private static func urlLink(_ address: String) -> PresentationResult.Link? {
        guard let url = try? DesktopLinkAction.validatedURL(address) else { return nil }
        return PresentationResult.Link(kind: .url, title: url.host ?? "Ссылка", address: url.absoluteString)
    }
}
