import Foundation

public enum TaskSource: String, Codable, Sendable {
    case obsidian, local
}

public struct TaskItem: Identifiable, Equatable, Sendable, Codable {
    /// Stable within a date. Obsidian tasks use `date#order`; local tasks use UUID.
    public let id: String
    public let title: String
    public let date: String
    public let isCompleted: Bool
    public let order: Int
    public let source: TaskSource
    public let isMoved: Bool
    public let createdAt: Date?
    public let completedAt: Date?
    public let lineNumber: Int?

    public init(id: String, title: String, date: String, isCompleted: Bool,
                order: Int, source: TaskSource, isMoved: Bool = false,
                createdAt: Date? = nil, completedAt: Date? = nil,
                lineNumber: Int? = nil) {
        self.id = id
        self.title = title
        self.date = date
        self.isCompleted = isCompleted
        self.order = order
        self.source = source
        self.isMoved = isMoved
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.lineNumber = lineNumber
    }
}

public struct TaskTarget: Equatable, Sendable {
    public let number: Int
    public let title: String
    public let lineNumber: Int?

    public init(number: Int, title: String, lineNumber: Int? = nil) {
        self.number = number
        self.title = title
        self.lineNumber = lineNumber
    }

    public init(task: TaskItem) {
        self.init(number: task.order, title: task.title, lineNumber: task.lineNumber)
    }
}

public struct TaskOperationRecord: Codable, Equatable, Sendable {
    public let operationID: String
    public let fingerprint: String
    public let action: String
    public let date: String
    public let targetDate: String?

    public init(operationID: String, fingerprint: String, action: String,
                date: String, targetDate: String? = nil) {
        self.operationID = operationID
        self.fingerprint = fingerprint
        self.action = action
        self.date = date
        self.targetDate = targetDate
    }
}

public struct TaskListResult: Sendable {
    public let date: String
    public let tasks: [TaskItem]
    public let source: TaskSource
    public let message: String

    public init(date: String, tasks: [TaskItem], source: TaskSource, message: String) {
        self.date = date
        self.tasks = tasks
        self.source = source
        self.message = message
    }
}

public struct TaskMutationResult: Sendable {
    public let date: String
    public let tasks: [TaskItem]
    public let source: TaskSource
    public let message: String

    public init(date: String, tasks: [TaskItem], source: TaskSource, message: String) {
        self.date = date
        self.tasks = tasks
        self.source = source
        self.message = message
    }
}

public enum TaskServiceError: Error, LocalizedError, Equatable {
    case missingTitle
    case missingDate
    case invalidDate(String)
    case invalidNumbers
    case taskNotFound(Int)
    case conflictingTask
    case unavailable
    case obsidianUnavailable(String)
    case fileTooLarge

    public var errorDescription: String? {
        switch self {
        case .missingTitle: "Нужно название задачи."
        case .missingDate: "Нужна дата задачи."
        case .invalidDate(let value): "Некорректная дата задачи: \(value)."
        case .invalidNumbers: "Укажи номера задач, например 1,3."
        case .taskNotFound(let number): "Задача №\(number) не найдена."
        case .conflictingTask: "Задача уже изменена; обнови список."
        case .unavailable: "Хранилище задач недоступно."
        case .obsidianUnavailable(let reason): "Obsidian недоступен: \(reason)"
        case .fileTooLarge: "Daily-заметка слишком большая для изменения."
        }
    }
}

public enum TaskDate {
    private static let monthNames: [String: Int] = [
        "января": 1, "февраля": 2, "марта": 3, "апреля": 4, "мая": 5, "июня": 6,
        "июля": 7, "августа": 8, "сентября": 9, "октября": 10, "ноября": 11, "декабря": 12,
        "январь": 1, "февраль": 2, "март": 3, "апрель": 4, "май": 5, "июнь": 6,
        "июль": 7, "август": 8, "сентябрь": 9, "октябрь": 10, "ноябрь": 11, "декабрь": 12,
    ]

    public static func today(now: Date = Date(), timeZone: TimeZone = .current) -> String {
        format(now, timeZone: timeZone)
    }

    public static func tomorrow(now: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return format(date, timeZone: timeZone)
    }

    public static func parse(_ raw: String, now: Date = Date(),
                             timeZone: TimeZone = .current) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "ё", with: "е")
            .lowercased()
        if ["сегодня", "today"].contains(value) { return today(now: now, timeZone: timeZone) }
        if ["завтра", "tomorrow"].contains(value) { return tomorrow(now: now, timeZone: timeZone) }
        if ["послезавтра", "after tomorrow"].contains(value) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return format(calendar.date(byAdding: .day, value: 2, to: now) ?? now, timeZone: timeZone)
        }
        if ["вчера", "yesterday"].contains(value) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return format(calendar.date(byAdding: .day, value: -1, to: now) ?? now, timeZone: timeZone)
        }
        if valid(value) { return value }
        let formats = ["dd.MM.yy", "dd.MM.yyyy", "d.M.yy", "d.M.yyyy"]
        for formatValue in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = timeZone
            formatter.dateFormat = formatValue
            if let date = formatter.date(from: value) {
                return format(date, timeZone: timeZone)
            }
        }
        let parts = value.split(separator: " ")
        if (parts.count == 2 || parts.count == 3), let day = Int(parts[0]),
           let month = monthNames[String(parts[1])] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            var components = calendar.dateComponents([.year], from: now)
            if parts.count == 3 {
                guard let year = Int(parts[2]), (1900...2200).contains(year) else { return nil }
                components.year = year
            }
            components.month = month
            components.day = day
            if let date = calendar.date(from: components) {
                return format(date, timeZone: timeZone)
            }
        }
        return nil
    }

    public static func startOfDay(_ value: String, timeZone: TimeZone) -> Date? {
        guard valid(value) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }

    public static func display(_ value: String) -> String {
        guard valid(value),
              let date = startOfDay(value, timeZone: TimeZone(secondsFromGMT: 0) ?? .current) else {
            return value
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "dd.MM.yy"
        return formatter.string(from: date)
    }

    public static func valid(_ value: String) -> Bool {
        guard value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else {
            return false
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }

    public static func format(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
