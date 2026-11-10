import Foundation
import RebeccAICore

enum ToolResultText {
    static func render(name: String, value: ToolValue) -> String {
        if name == "math", case let .object(fields) = value,
           case let .string(message)? = fields["message"] {
            return message
        }
        if ["open_app_named", "open_app_choice"].contains(name), case let .object(fields) = value,
           case let .string(appName)? = fields["name"], case let .string(status)? = fields["status"] {
            return status == "active" ? "Приложение \(appName) запущено и активно." : "Приложение \(appName) запущено; активность не подтверждена."
        }
        if ["open_site", "open_url", "youtube_search"].contains(name),
           case let .object(fields) = value, fields["status"] == .string("dispatched") {
            return "Ссылка передана браузеру; загрузка страницы не проверена."
        }
        if name == "system_stats", case let .object(fields) = value {
            return [
                "CPU: \(percent(fields["cpu_percent"]))",
                "RAM (оценка): \(bytes(fields["memory_used_bytes"])) из \(bytes(fields["memory_total_bytes"]))",
                "Диск свободно: \(bytes(fields["disk_available_bytes"])) из \(bytes(fields["disk_total_bytes"]))",
                "Батарея: \(percent(fields["battery_percent"]))\(power(fields["on_battery"]))",
            ].joined(separator: "\n")
        }
        if name == "top_processes", case let .array(items) = value {
            if items.isEmpty { return "Процессы не найдены." }
            return items.compactMap { item in
                guard case let .object(fields) = item, case let .string(process)? = fields["name"],
                      case let .integer(pid)? = fields["pid"] else { return nil }
                return "\(process) (\(pid)) · CPU \(percent(fields["cpu_percent"])) · RAM \(bytes(fields["memory_bytes"]))"
            }.joined(separator: "\n")
        }
        if name == "find_files", case let .object(fields) = value, case let .array(items)? = fields["paths"] {
            let paths = items.compactMap { item -> String? in
                if case let .string(path) = item { return path }; return nil
            }
            guard !paths.isEmpty else { return "Ничего не найдено." }
            let suffix = fields["truncated"] == .boolean(true) ? "\nПоказаны не все результаты." : ""
            return paths.joined(separator: "\n") + suffix
        }
        guard let data = try? JSONEncoder().encode(value) else { return "Не удалось показать результат." }
        return String(decoding: data, as: UTF8.self)
    }

    private static func percent(_ value: ToolValue?) -> String {
        switch value {
        case .number(let number): return String(format: "%.1f%%", number)
        case .integer(let number): return "\(number)%"
        default: return "недоступно"
        }
    }

    private static func bytes(_ value: ToolValue?) -> String {
        guard case let .integer(number)? = value else { return "недоступно" }
        return ByteCountFormatter.string(fromByteCount: Int64(number), countStyle: .memory)
    }

    private static func power(_ value: ToolValue?) -> String {
        guard case let .boolean(onBattery)? = value else { return "" }
        return onBattery ? " · от батареи" : " · от сети"
    }
}
