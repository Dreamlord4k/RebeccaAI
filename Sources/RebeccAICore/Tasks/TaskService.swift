import Foundation

/// Tasks are date-only. When Obsidian is configured its daily notes are the
/// source of truth; otherwise a small local store is used with 7-day retention.
public struct TaskService: Sendable {
    private let store: TaskStore
    private let now: @Sendable () -> Date
    private let timeZone: @Sendable () -> TimeZone

    public init(store: TaskStore, now: @escaping @Sendable () -> Date = { Date() },
                timeZone: @escaping @Sendable () -> TimeZone = { .current }) {
        self.store = store
        self.now = now
        self.timeZone = timeZone
    }

    public func list(date rawDate: String? = nil, obsidian: ObsidianSettings? = nil) async throws -> TaskListResult {
        let date = try resolvedDate(rawDate)
        if usesObsidian(obsidian), let obsidian {
            let tasks = try ObsidianTaskStore.list(date: date, settings: obsidian, timeZone: timeZone())
            return TaskListResult(date: date, tasks: tasks, source: .obsidian,
                                  message: tasks.isEmpty ? "Задач на \(TaskDate.display(date)) нет."
                                    : "Задачи на \(TaskDate.display(date)): \(tasks.count).")
        }
        let tasks = try await store.list(date: date)
        return TaskListResult(date: date, tasks: tasks, source: .local,
                              message: tasks.isEmpty ? "Задач на \(TaskDate.display(date)) нет."
                                : "Задачи на \(TaskDate.display(date)): \(tasks.count).")
    }

    public func add(title: String, date rawDate: String?, obsidian: ObsidianSettings? = nil) async throws -> TaskMutationResult {
        let date = try resolvedDate(rawDate)
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw TaskServiceError.missingTitle }
        if usesObsidian(obsidian), let obsidian {
            let tasks = try ObsidianTaskStore.add(title: clean, date: date, settings: obsidian,
                                                  timeZone: timeZone())
            return TaskMutationResult(date: date, tasks: tasks, source: .obsidian,
                                      message: "Задача добавлена на \(TaskDate.display(date)).")
        }
        let tasks = try await store.add(title: clean, date: date)
        return TaskMutationResult(date: date, tasks: tasks, source: .local,
                                  message: "Задача добавлена на \(TaskDate.display(date)).")
    }

    public func setCompleted(date rawDate: String?, numbers: [Int], completed: Bool,
                             obsidian: ObsidianSettings? = nil) async throws -> TaskMutationResult {
        let date = try resolvedDate(rawDate)
        if usesObsidian(obsidian), let obsidian {
            let tasks = try ObsidianTaskStore.setCompleted(date: date, numbers: numbers,
                                                          completed: completed,
                                                          settings: obsidian,
                                                          timeZone: timeZone())
            return TaskMutationResult(date: date, tasks: tasks, source: .obsidian,
                                      message: completed ? "Задачи отмечены выполненными."
                                        : "Отметка снята.")
        }
        let tasks = try await store.setCompleted(date: date, numbers: numbers, completed: completed)
        return TaskMutationResult(date: date, tasks: tasks, source: .local,
                                  message: completed ? "Задачи отмечены выполненными." : "Отметка снята.")
    }

    public func move(numbers: [Int], from rawFrom: String?, to rawTo: String?,
                     obsidian: ObsidianSettings? = nil) async throws -> TaskMutationResult {
        let from = try resolvedDate(rawFrom)
        guard let to = TaskDate.parse(rawTo ?? "", now: now(), timeZone: timeZone()),
              TaskDate.valid(to) else {
            throw TaskServiceError.invalidDate(rawTo ?? "")
        }
        if usesObsidian(obsidian), let obsidian {
            let result = try ObsidianTaskStore.move(numbers: numbers, from: from, to: to,
                                                    settings: obsidian, timeZone: timeZone())
            return TaskMutationResult(date: to, tasks: result.to, source: .obsidian,
                                      message: "Задачи перенесены с \(TaskDate.display(from)) на \(TaskDate.display(to)).")
        }
        let result = try await store.move(numbers: numbers, from: from, to: to)
        return TaskMutationResult(date: to, tasks: result.to, source: .local,
                                  message: "Задачи перенесены с \(TaskDate.display(from)) на \(TaskDate.display(to)).")
    }

    public func cleanup() async throws {
        try await store.cleanup(now: now())
    }

    public func today() -> String {
        TaskDate.today(now: now(), timeZone: timeZone())
    }

    public func usesObsidian(_ settings: ObsidianSettings?) -> Bool {
        guard let settings else { return false }
        return !settings.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !settings.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func resolvedDate(_ raw: String?) throws -> String {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return today()
        }
        guard let date = TaskDate.parse(raw, now: now(), timeZone: timeZone()) else {
            throw TaskServiceError.invalidDate(raw)
        }
        return date
    }
}
