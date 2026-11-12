import Foundation

public actor TaskNoticeStateStore {
    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    public func load() -> TaskNoticeState {
        guard let data = try? Data(contentsOf: file),
              let state = try? JSONDecoder().decode(TaskNoticeState.self, from: data) else {
            return TaskNoticeState()
        }
        return state
    }

    public func save(_ state: TaskNoticeState) throws {
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(state).write(to: file, options: .atomic)
    }
}

/// Local task notifications. It reads task lists (Obsidian or local), emits
/// morning/review/missed notices, and schedules one-shot timers. It never calls
/// a model.
public actor TaskNoticeScheduler {
    private let service: TaskService
    private let obsidian: @Sendable () -> ObsidianSettings?
    private let hours: @Sendable () -> (morning: Int, review: Int)
    private let now: @Sendable () -> Date
    private let timeZone: @Sendable () -> TimeZone
    private let stateStore: TaskNoticeStateStore
    private let onNotice: @Sendable (TaskNotice) async -> Bool
    private var timer: Task<Void, Never>?
    private var started = false

    public init(service: TaskService,
                obsidian: @escaping @Sendable () -> ObsidianSettings?,
                stateStore: TaskNoticeStateStore,
                hours: @escaping @Sendable () -> (morning: Int, review: Int),
                now: @escaping @Sendable () -> Date = { Date() },
                timeZone: @escaping @Sendable () -> TimeZone = { .current },
                onNotice: @escaping @Sendable (TaskNotice) async -> Bool) {
        self.service = service
        self.obsidian = obsidian
        self.stateStore = stateStore
        self.hours = hours
        self.now = now
        self.timeZone = timeZone
        self.onNotice = onNotice
    }

    public func start() async {
        guard !started else { return }
        started = true
        await reconcile()
    }

    public func handle() async {
        guard started else { return }
        await reconcile()
    }

    public func stop() {
        started = false
        timer?.cancel()
        timer = nil
    }

    public func timerFired() async {
        guard started else { return }
        await reconcile()
    }

    private func reconcile() async {
        let timestamp = now()
        let zone = timeZone()
        let state = await stateStore.load()
        var tasksByDate: [String: [TaskItem]] = [:]
        do {
            let today = TaskDate.today(now: timestamp, timeZone: zone)
            for offset in -TaskNoticePlanner.retentionDays...0 {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = zone
                guard let day = calendar.date(byAdding: .day, value: offset, to: timestamp) else { continue }
                let value = TaskDate.format(day, timeZone: zone)
                if value == today || offset >= -TaskNoticePlanner.retentionDays {
                    tasksByDate[value] = try await service.list(date: value, obsidian: obsidian()).tasks
                }
            }
        } catch {
            NSLog("RebeccAI task notices unavailable: %@", error.localizedDescription)
            schedule(timestamp.addingTimeInterval(ReminderSchedule.retrySeconds))
            return
        }
        let configured = hours()
        let plan = TaskNoticePlanner.plan(now: timestamp, timeZone: zone,
                                          tasksByDate: tasksByDate, state: state,
                                          morningHour: configured.morning,
                                          reviewHour: configured.review)
        var delivered = true
        for notice in plan.notices {
            let accepted = await onNotice(notice)
            delivered = delivered && accepted
        }
        if delivered, plan.state != state {
            try? await stateStore.save(plan.state)
        }
        schedule(plan.next)
    }

    private func schedule(_ next: Date?) {
        timer?.cancel()
        timer = nil
        guard started, let next else { return }
        let seconds = ReminderSchedule.delay(until: next, now: now())
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.timerFired()
        }
    }
}
