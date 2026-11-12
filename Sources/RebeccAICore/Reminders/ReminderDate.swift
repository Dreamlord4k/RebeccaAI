import Foundation

public enum ReminderDateError: Error, LocalizedError, Equatable {
    case invalidTimeZone(String)
    case invalidDate(String)
    case invalidTime(String)
    case missingReminderTime
    case ambiguousLocalTime
    case nonexistentLocalTime
    case pastDue
    case pastReminder

    public var errorDescription: String? {
        switch self {
        case .invalidTimeZone(let value): "Неизвестный часовой пояс: \(value)."
        case .invalidDate(let value): "Некорректная дата: \(value)."
        case .invalidTime(let value): "Некорректное время: \(value)."
        case .missingReminderTime: "Для дедлайна без времени нужно указать час напоминания."
        case .ambiguousLocalTime: "Это время существует дважды из-за перевода часов; уточни, какой вариант нужен."
        case .nonexistentLocalTime: "Такого местного времени нет из-за перевода часов; уточни время."
        case .pastDue: "Срок уже прошёл; укажи будущую дату и время."
        case .pastReminder: "Время напоминания уже прошло; укажи будущее время."
        }
    }
}

public enum ReminderDate {
    public static func timeZone(_ raw: String?, fallback: TimeZone = .current) throws -> TimeZone {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return fallback
        }
        guard let zone = TimeZone(identifier: raw) else {
            throw ReminderDateError.invalidTimeZone(raw)
        }
        return zone
    }

    /// Timed deadline. An explicit offset is accepted as-is; a local value is
    /// resolved in `timeZone` and rejected when DST makes it ambiguous or
    /// nonexistent.
    public static func timed(_ raw: String, timeZone: TimeZone, now: Date = Date()) throws -> Date {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw ReminderDateError.invalidDate(raw) }
        if value.range(of: #"(?i)(Z|[+-]\d{2}:?\d{2})$"#, options: .regularExpression) != nil {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: value) { return date }
            throw ReminderDateError.invalidDate(raw)
        }
        if let iso = isoLocal(value), iso != value {
            return try localTimed(iso, timeZone: timeZone, raw: raw)
        }
        if isoLocal(value) != nil {
            return try localTimed(value, timeZone: timeZone, raw: raw)
        }
        return try relativeTimed(value, timeZone: timeZone, now: now, raw: raw)
    }

    /// All-day deadline plus the separately requested reminder hour.
    public static func allDay(date rawDate: String, reminderTime rawTime: String,
                              timeZone: TimeZone) throws -> (dueAt: Date, fireAt: Date) {
        let value = rawDate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validDay(value) else { throw ReminderDateError.invalidDate(rawDate) }
        let time = rawTime.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validClock(time) else {
            if time.isEmpty { throw ReminderDateError.missingReminderTime }
            throw ReminderDateError.invalidTime(rawTime)
        }
        guard let day = dayFormatter(timeZone: timeZone).date(from: value) else {
            throw ReminderDateError.invalidDate(rawDate)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) else {
            throw ReminderDateError.invalidDate(rawDate)
        }
        let fireAt = try localTimed("\(value)T\(time):00", timeZone: timeZone, raw: rawTime)
        return (nextDay, fireAt)
    }

    public static func localDateTime(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    public static func localDate(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    public static func startOfDay(_ date: Date, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.startOfDay(for: date)
    }

    public static func startOfDay(_ value: String, timeZone: TimeZone) throws -> Date {
        guard validDay(value), let date = dayFormatter(timeZone: timeZone).date(from: value) else {
            throw ReminderDateError.invalidDate(value)
        }
        return startOfDay(date, timeZone: timeZone)
    }

    public static func endOfDay(_ value: String, timeZone: TimeZone) throws -> Date {
        let start = try startOfDay(value, timeZone: timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let next = calendar.date(byAdding: .day, value: 1, to: start) else {
            throw ReminderDateError.invalidDate(value)
        }
        return next
    }

    public static func validDay(_ value: String) -> Bool {
        guard value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else {
            return false
        }
        let formatter = dayFormatter(timeZone: TimeZone(secondsFromGMT: 0) ?? .current)
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }

    private static func isoLocal(_ value: String) -> String? {
        guard value.range(of: #"^\d{4}-\d{2}-\d{2}[T ]\d{1,2}:\d{2}(?::\d{2})?$"#,
                          options: .regularExpression) != nil else { return nil }
        return value.replacingOccurrences(of: " ", with: "T")
    }

    private static func relativeTimed(_ value: String, timeZone: TimeZone, now: Date,
                                      raw: String) throws -> Date {
        let lower = value.lowercased().replacingOccurrences(of: " at ", with: " ")
        if let duration = relativeDuration(lower) {
            return now.addingTimeInterval(duration)
        }
        guard let clock = relativeClock(lower) else { throw ReminderDateError.invalidDate(raw) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day: Date
        if let dateRange = lower.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression) {
            let dateText = String(lower[dateRange])
            guard validDay(dateText), let parsed = dayFormatter(timeZone: timeZone).date(from: dateText) else {
                throw ReminderDateError.invalidDate(raw)
            }
            day = parsed
        } else if lower.contains("послезавтра") || lower.contains("after tomorrow") {
            guard let value = calendar.date(byAdding: .day, value: 2,
                                            to: calendar.startOfDay(for: now)) else {
                throw ReminderDateError.invalidDate(raw)
            }
            day = value
        } else if lower.contains("завтра") || lower.contains("tomorrow") {
            guard let value = calendar.date(byAdding: .day, value: 1,
                                            to: calendar.startOfDay(for: now)) else {
                throw ReminderDateError.invalidDate(raw)
            }
            day = value
        } else if lower.contains("сегодня") || lower.contains("today") {
            day = calendar.startOfDay(for: now)
        } else if let offset = relativeDayOffset(lower) {
            guard let value = calendar.date(byAdding: .day, value: offset,
                                            to: calendar.startOfDay(for: now)) else {
                throw ReminderDateError.invalidDate(raw)
            }
            day = value
        } else {
            throw ReminderDateError.invalidDate(raw)
        }
        let dayText = localDate(day, timeZone: timeZone)
        return try localTimed("\(dayText)T\(clock):00", timeZone: timeZone, raw: raw)
    }

    private static func relativeClock(_ value: String) -> String? {
        guard let match = value.range(of: #"(?<!\d)(\d{1,2}):(\d{2})(?!\d)"#,
                                      options: .regularExpression) else { return nil }
        let text = String(value[match])
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else {
            return nil
        }
        return String(format: "%02d:%02d", parts[0], parts[1])
    }

    private static func relativeDuration(_ value: String) -> TimeInterval? {
        let patterns: [(String, TimeInterval)] = [
            (#"(?:через|in)?\s*(\d+)\s*(?:секунд[аы]?|секунд|seconds?|сек)"#, 1),
            (#"(?:через|in)?\s*(\d+)\s*(?:минут[аы]?|минут|minutes?|мин)"#, 60),
            (#"(?:через|in)?\s*(\d+)\s*(?:час[аов]*|hours?|ч)"#, 3_600),
            (#"(?:через|in)?\s*(\d+)\s*(?:недел[юияь]*|weeks?)"#, 7 * 86_400),
        ]
        for (pattern, unit) in patterns {
            guard let match = value.range(of: pattern, options: .regularExpression) else { continue }
            let text = String(value[match])
            guard let number = text.split(whereSeparator: { !$0.isNumber }).compactMap({ Int($0) }).first,
                  number > 0 else { continue }
            return TimeInterval(number) * unit
        }
        return nil
    }

    private static func relativeDayOffset(_ value: String) -> Int? {
        let patterns = [
            #"через\s+(\d+)\s+(?:день|дня|дней)"#,
            #"in\s+(\d+)\s+days?"#,
        ]
        for pattern in patterns {
            guard let match = value.range(of: pattern, options: .regularExpression) else { continue }
            let text = String(value[match])
            let number = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.first
            return number
        }
        return nil
    }

    private static func localTimed(_ value: String, timeZone: TimeZone, raw: String) throws -> Date {
        guard let components = localComponents(value), validDay(components.day),
              (0...23).contains(components.hour), (0...59).contains(components.minute),
              (0...59).contains(components.second) else {
            throw ReminderDateError.invalidDate(raw)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.isLenient = false
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        var date = formatter.date(from: value)
        if date == nil {
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
            date = formatter.date(from: value)
        }
        guard let parsed = date else { throw ReminderDateError.nonexistentLocalTime }
        let expected = formatter.string(from: parsed)
        let offset = timeZone.secondsFromGMT(for: parsed)
        let localEpoch = parsed.timeIntervalSince1970 + Double(offset)
        let offsets = Set([
            timeZone.secondsFromGMT(for: parsed.addingTimeInterval(-12 * 3_600)),
            offset,
            timeZone.secondsFromGMT(for: parsed.addingTimeInterval(12 * 3_600)),
        ])
        var candidates = Set<Date>()
        for candidateOffset in offsets {
            let candidate = Date(timeIntervalSince1970: localEpoch - Double(candidateOffset))
            if formatter.string(from: candidate) == expected { candidates.insert(candidate) }
        }
        if candidates.isEmpty { throw ReminderDateError.nonexistentLocalTime }
        if candidates.count > 1 { throw ReminderDateError.ambiguousLocalTime }
        return candidates.first ?? parsed
    }

    private static func dayFormatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    private struct LocalComponents {
        let day: String
        let hour: Int
        let minute: Int
        let second: Int
    }

    private static func localComponents(_ value: String) -> LocalComponents? {
        guard let match = value.range(of: #"^(\d{4}-\d{2}-\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?$"#,
                                     options: .regularExpression) else { return nil }
        let text = value[match]
        let parts = text.split(separator: "T")
        guard parts.count == 2 else { return nil }
        let day = String(parts[0])
        let clock = parts[1].split(separator: ":")
        guard clock.count == 2 || clock.count == 3,
              let hour = Int(clock[0]), let minute = Int(clock[1]) else { return nil }
        let second = clock.count == 3 ? Int(clock[2]) ?? -1 : 0
        return LocalComponents(day: day, hour: hour, minute: minute, second: second)
    }

    private static func validClock(_ value: String) -> Bool {
        guard value.range(of: #"^\d{2}:\d{2}$"#, options: .regularExpression) != nil else {
            return false
        }
        let parts = value.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 && (0...23).contains(parts[0]) && (0...59).contains(parts[1])
    }
}
