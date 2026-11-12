import Foundation

public struct PlannedReminderOccurrence: Equatable, Sendable {
    public let kind: ReminderOccurrenceKind
    public let fireAt: Date

    public init(kind: ReminderOccurrenceKind, fireAt: Date) {
        self.kind = kind
        self.fireAt = fireAt
    }
}

public enum ReminderUrgency: String, Sendable, CaseIterable {
    case urgent, short, medium, long, dateOnly

    public var priority: Int {
        switch self {
        case .urgent: 68
        case .short: 66
        case .medium: 64
        case .long: 62
        case .dateOnly: 63
        }
    }
}

public enum ReminderPlanner {
    public static let dueSoonSeconds: TimeInterval = 10 * 60
    public static let shortSeconds: TimeInterval = 60 * 60
    public static let mediumSeconds: TimeInterval = 24 * 60 * 60

    /// Builds the user's notification plan from the time remaining at creation
    /// or reschedule time. Only future occurrences are returned; no invented
    /// past notifications.
    public static func plan(dueAt: Date, isAllDay: Bool, timeZone: TimeZone,
                            now: Date) -> [PlannedReminderOccurrence] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let due = PlannedReminderOccurrence(kind: .due, fireAt: dueAt)
        if isAllDay {
            let previousNoon = localNoon(dayOffset: -1, from: dueAt, calendar: calendar)
            let fifteenBefore = dueAt.addingTimeInterval(-14 * 60)
            var result = [PlannedReminderOccurrence]()
            if previousNoon > now, previousNoon < dueAt {
                result.append(.init(kind: .early, fireAt: previousNoon))
            }
            if fifteenBefore > now, fifteenBefore < dueAt {
                result.append(.init(kind: .early, fireAt: fifteenBefore))
            }
            result.append(due)
            return result
        }

        let lead = dueAt.timeIntervalSince(now)
        var result = [PlannedReminderOccurrence]()
        if lead > dueSoonSeconds {
            let minutes: TimeInterval = lead <= shortSeconds ? 5 : (lead <= mediumSeconds ? 15 : 0)
            if minutes > 0 {
                let early = dueAt.addingTimeInterval(-minutes * 60)
                if early > now, early < dueAt {
                    result.append(.init(kind: .early, fireAt: early))
                }
            } else {
                let previousNoon = localNoon(dayOffset: -1, from: dueAt, calendar: calendar)
                if previousNoon > now, previousNoon < dueAt {
                    result.append(.init(kind: .early, fireAt: previousNoon))
                }
            }
        }
        result.append(due)
        return result
    }

    public static func urgency(dueAt: Date, isAllDay: Bool, now: Date) -> ReminderUrgency {
        if isAllDay { return .dateOnly }
        let lead = dueAt.timeIntervalSince(now)
        if lead <= dueSoonSeconds { return .urgent }
        if lead <= shortSeconds { return .short }
        if lead <= mediumSeconds { return .medium }
        return .long
    }

    private static func localNoon(dayOffset: Int, from date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        guard let day = calendar.date(byAdding: .day, value: dayOffset, to: start),
              let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) else {
            return date
        }
        return noon
    }
}
