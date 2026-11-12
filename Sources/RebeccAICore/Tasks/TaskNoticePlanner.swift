import Foundation

public enum TaskNoticeKind: String, Codable, Sendable {
    case morning, review, missed
}

public struct TaskNotice: Sendable {
    public let kind: TaskNoticeKind
    public let dates: [String]
    public let tasks: [TaskItem]
    public let message: String

    public init(kind: TaskNoticeKind, dates: [String], tasks: [TaskItem], message: String) {
        self.kind = kind
        self.dates = dates
        self.tasks = tasks
        self.message = message
    }
}

public struct TaskNoticeState: Codable, Equatable, Sendable {
    public var morningDates: [String]
    public var reviewedDates: [String]

    public init(morningDates: [String] = [], reviewedDates: [String] = []) {
        self.morningDates = morningDates
        self.reviewedDates = reviewedDates
    }
}

public enum TaskNoticePlanner {
    public static let morningHour = 12
    public static let reviewHour = 23
    public static let retentionDays = 7

    public static func plan(now: Date, timeZone: TimeZone,
                            tasksByDate: [String: [TaskItem]],
                            state: TaskNoticeState,
                            morningHour: Int = 12, reviewHour: Int = 23) -> (notices: [TaskNotice], state: TaskNoticeState, next: Date?) {
        var nextState = state
        let today = TaskDate.today(now: now, timeZone: timeZone)
        var notices: [TaskNotice] = []
        let pendingToday = pending(tasksByDate[today] ?? [])

        let hour = localHour(now, timeZone)
        if hour >= morningHour, hour < reviewHour,
           !nextState.morningDates.contains(today), !pendingToday.isEmpty {
            notices.append(TaskNotice(
                kind: .morning, dates: [today], tasks: pendingToday,
                message: "Задачи на сегодня: \(pendingToday.count)."
            ))
            append(today, to: &nextState.morningDates)
        }
        if hour >= reviewHour,
           !nextState.reviewedDates.contains(today), !pendingToday.isEmpty {
            notices.append(TaskNotice(
                kind: .review, dates: [today], tasks: pendingToday,
                message: "Отметьте, какие задачи реализованы."
            ))
            append(today, to: &nextState.reviewedDates)
        }

        var missedDates: [String] = []
        var missedTasks: [TaskItem] = []
        for offset in 1...retentionDays {
            guard let day = dayString(offset: -offset, from: now, timeZone: timeZone) else { continue }
            let dayTasks = pending(tasksByDate[day] ?? [])
            guard !dayTasks.isEmpty, !nextState.reviewedDates.contains(day) else { continue }
            missedDates.append(day)
            missedTasks.append(contentsOf: dayTasks)
            append(day, to: &nextState.reviewedDates)
        }
        if !missedDates.isEmpty {
            notices.append(TaskNotice(
                kind: .missed, dates: Array(missedDates.reversed()), tasks: missedTasks,
                message: "Есть неотмеченные задачи за \(missedDates.reversed().map(TaskDate.display).joined(separator: ", "))."
            ))
        }

        nextState.morningDates = Array(nextState.morningDates.suffix(32))
        nextState.reviewedDates = Array(nextState.reviewedDates.suffix(32))
        return (notices, nextState, nextWake(now: now, timeZone: timeZone, state: nextState,
                                             morningHour: morningHour, reviewHour: reviewHour))
    }

    public static func nextWake(now: Date, timeZone: TimeZone, state: TaskNoticeState,
                                morningHour: Int = 12, reviewHour: Int = 23) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = TaskDate.today(now: now, timeZone: timeZone)
        let candidates: [Date] = [
            localTime(hour: morningHour, date: today, timeZone: timeZone),
            localTime(hour: reviewHour, date: today, timeZone: timeZone),
            localTime(hour: morningHour, date: dayString(offset: 1, from: now, timeZone: timeZone) ?? today,
                      timeZone: timeZone),
        ].compactMap { $0 }.filter { $0 > now }
        return candidates.min()
    }

    private static func pending(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.filter { !$0.isCompleted && !$0.isMoved }
    }

    private static func append(_ value: String, to values: inout [String]) {
        if !values.contains(value) { values.append(value) }
    }

    private static func localHour(_ date: Date, _ timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: date)
    }

    private static func localTime(hour: Int, date: String, timeZone: TimeZone) -> Date? {
        guard let start = TaskDate.startOfDay(date, timeZone: timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(byAdding: .hour, value: hour, to: start)
    }

    private static func dayString(offset: Int, from date: Date, timeZone: TimeZone) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let changed = calendar.date(byAdding: .day, value: offset, to: date) else { return nil }
        return TaskDate.format(changed, timeZone: timeZone)
    }
}
