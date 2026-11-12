import Foundation

/// Tasks are date-only. When Obsidian is configured its daily notes are the
/// source of truth; otherwise a small local store is used with 7-day retention.
public struct TaskService: Sendable {
    private let store: TaskStore
    private let journal: TaskOperationJournal?
    private let now: @Sendable () -> Date
    private let timeZone: @Sendable () -> TimeZone

    public init(store: TaskStore, journal: TaskOperationJournal? = nil,
                now: @escaping @Sendable () -> Date = { Date() },
                timeZone: @escaping @Sendable () -> TimeZone = { .current }) {
        self.store = store
        self.journal = journal
        self.now = now
        self.timeZone = timeZone
    }

    public func list(date rawDate: String? = nil, obsidian: ObsidianSettings? = nil) async throws -> TaskListResult {
        let date = try resolvedDate(rawDate)
        if usesObsidian(obsidian), let obsidian {
            let zone = timeZone()
            let tasks = try await Task.detached(priority: .userInitiated) {
                try ObsidianTaskStore.list(date: date, settings: obsidian, timeZone: zone)
            }.value
            return TaskListResult(date: date, tasks: tasks, source: .obsidian,
                                  message: tasks.isEmpty ? "Задач на \(TaskDate.display(date)) нет."
                                    : "Задачи на \(TaskDate.display(date)): \(tasks.count).")
        }
        let tasks = try await store.list(date: date)
        return TaskListResult(date: date, tasks: tasks, source: .local,
                              message: tasks.isEmpty ? "Задач на \(TaskDate.display(date)) нет."
                                : "Задачи на \(TaskDate.display(date)): \(tasks.count).")
    }

    public func add(title: String, date rawDate: String?, obsidian: ObsidianSettings? = nil,
                    operationID: String? = nil, fingerprint: String = "") async throws -> TaskMutationResult {
        let date = try resolvedDate(rawDate)
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw TaskServiceError.missingTitle }
        if usesObsidian(obsidian), let obsidian {
            let replay = try await beginJournal(operationID: operationID, fingerprint: fingerprint,
                                                action: "add", date: date, targetDate: nil)
            let zone = timeZone()
            let tasks = try await Task.detached(priority: .userInitiated) {
                try ObsidianTaskStore.list(date: date, settings: obsidian, timeZone: zone)
            }.value
            if replay == .done || (replay == .pending && tasks.contains { $0.title == clean }) {
                try await finishJournal(operationID)
                return TaskMutationResult(date: date, tasks: tasks, source: .obsidian,
                                          message: "Задача уже добавлена на \(TaskDate.display(date)).")
            }
            let updated = try await Task.detached(priority: .userInitiated) {
                try ObsidianTaskStore.add(title: clean, date: date, settings: obsidian, timeZone: zone)
            }.value
            try await finishJournal(operationID)
            return TaskMutationResult(date: date, tasks: updated, source: .obsidian,
                                      message: "Задача добавлена на \(TaskDate.display(date)).")
        }
        let tasks = try await store.add(title: clean, date: date, operationID: operationID,
                                        fingerprint: fingerprint)
        return TaskMutationResult(date: date, tasks: tasks, source: .local,
                                  message: "Задача добавлена на \(TaskDate.display(date)).")
    }

    public func setCompleted(date rawDate: String?, numbers: [Int], completed: Bool,
                             obsidian: ObsidianSettings? = nil,
                             expectedTargets: [TaskTarget] = []) async throws -> TaskMutationResult {
        let date = try resolvedDate(rawDate)
        if usesObsidian(obsidian), let obsidian {
            let zone = timeZone()
            let tasks = try await Task.detached(priority: .userInitiated) {
                try ObsidianTaskStore.setCompleted(date: date, numbers: numbers,
                                                   completed: completed, settings: obsidian,
                                                   timeZone: zone, expectedTargets: expectedTargets)
            }.value
            return TaskMutationResult(date: date, tasks: tasks, source: .obsidian,
                                      message: completed ? "Задачи отмечены выполненными."
                                        : "Отметка снята.")
        }
        let tasks = try await store.setCompleted(date: date, numbers: numbers,
                                                 completed: completed, expectedTargets: expectedTargets)
        return TaskMutationResult(date: date, tasks: tasks, source: .local,
                                  message: completed ? "Задачи отмечены выполненными." : "Отметка снята.")
    }

    public func move(numbers: [Int], from rawFrom: String?, to rawTo: String?,
                     obsidian: ObsidianSettings? = nil,
                     expectedTargets: [TaskTarget] = [],
                     operationID: String? = nil, fingerprint: String = "") async throws -> TaskMutationResult {
        let from = try resolvedDate(rawFrom)
        guard let to = TaskDate.parse(rawTo ?? "", now: now(), timeZone: timeZone()),
              TaskDate.valid(to) else {
            throw TaskServiceError.invalidDate(rawTo ?? "")
        }
        if usesObsidian(obsidian), let obsidian {
            let replay = try await beginJournal(operationID: operationID, fingerprint: fingerprint,
                                                action: "move", date: from, targetDate: to)
            let zone = timeZone()
            let oldTasks = try await Task.detached(priority: .userInitiated) {
                try ObsidianTaskStore.list(date: from, settings: obsidian, timeZone: zone)
            }.value
            let newTasks = try await Task.detached(priority: .userInitiated) {
                try ObsidianTaskStore.list(date: to, settings: obsidian, timeZone: zone)
            }.value
            let selectedTitles = oldTasks.filter { numbers.contains($0.order) }.map(\.title)
            if replay == .done || (replay == .pending
                && selectedTitles.allSatisfy { title in
                    oldTasks.contains { $0.title == title && $0.isMoved }
                        && newTasks.contains { $0.title == title }
                }) {
                try await finishJournal(operationID)
                return TaskMutationResult(date: to, tasks: newTasks, source: .obsidian,
                                          message: "Задачи уже перенесены.")
            }
            let result = try await Task.detached(priority: .userInitiated) {
                try ObsidianTaskStore.move(numbers: numbers, from: from, to: to,
                                           settings: obsidian, timeZone: zone,
                                           expectedTargets: expectedTargets)
            }.value
            try await finishJournal(operationID)
            return TaskMutationResult(date: to, tasks: result.to, source: .obsidian,
                                      message: "Задачи перенесены с \(TaskDate.display(from)) на \(TaskDate.display(to)).")
        }
        let result = try await store.move(numbers: numbers, from: from, to: to,
                                          expectedTargets: expectedTargets,
                                          operationID: operationID, fingerprint: fingerprint)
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

    private func beginJournal(operationID: String?, fingerprint: String, action: String,
                              date: String, targetDate: String?) async throws -> TaskOperationJournal.Replay {
        guard let operationID, !operationID.isEmpty, let journal else { return .none }
        return try await journal.begin(operationID: operationID, fingerprint: fingerprint,
                                       action: action, date: date, targetDate: targetDate)
    }

    private func finishJournal(_ operationID: String?) async throws {
        guard let operationID, !operationID.isEmpty, let journal else { return }
        try await journal.finish(operationID: operationID)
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
