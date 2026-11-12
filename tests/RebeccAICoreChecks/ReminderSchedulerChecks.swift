import Foundation
import RebeccAICore

private final class SchedulerClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private actor SchedulerWakeBox {
    private var events: [ReminderWake] = []
    func append(_ wake: ReminderWake) { events.append(wake) }
    func snapshot() -> [ReminderWake] { events }
}

private actor TaskNoticeBox {
    private var events: [TaskNotice] = []
    func append(_ notice: TaskNotice) { events.append(notice) }
    func snapshot() -> [TaskNotice] { events }
}

private func schedulerDate(_ value: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)!
}

private func schedulerRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("RebeccAI-Scheduler-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func schedulerCheck(_ name: String, _ body: () async throws -> Bool) async -> (String, Bool) {
    do { return (name, try await body()) }
    catch {
        fputs("scheduler check error (\(name)): \(error)\n", stderr)
        return (name, false)
    }
}

func reminderSchedulerChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let now = schedulerDate("2026-11-12T10:00:00+05:00")
    let zone = TimeZone(identifier: "Asia/Yekaterinburg")!

    results.append(await schedulerCheck("reminder scheduler emits one wake and no duplicate") {
        let root = try schedulerRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = SchedulerClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"), now: { clock.now })
        let service = ReminderService(store: store, now: { clock.now }, timeZone: { zone })
        _ = try await service.create(ReminderDraft(
            title: "Секунда", dueAt: "30 seconds", timeZone: "Asia/Yekaterinburg"))
        let box = SchedulerWakeBox()
        let scheduler = ReminderScheduler(service: service, now: { clock.now },
                                          onWake: { wake in await box.append(wake) })
        await scheduler.start()
        clock.now = now.addingTimeInterval(31)
        await scheduler.handle(.manual)
        let events = await box.snapshot()
        if let occurrence = events.first?.pending.first {
            _ = try await service.markDisplayed(occurrenceID: occurrence.id)
        }
        await scheduler.handle(.manual)
        let afterDisplay = await box.snapshot()
        await scheduler.stop()
        return events.count == 1 && events.first?.pending.count == 1
            && afterDisplay.count == 1
    })

    results.append(await schedulerCheck("reminder display survives restart without duplicate") {
        let root = try schedulerRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = SchedulerClock(now)
        let file = root.appendingPathComponent("reminders.json")
        let store = ReminderStore(file: file, now: { clock.now })
        let service = ReminderService(store: store, now: { clock.now }, timeZone: { zone })
        _ = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "30 seconds", timeZone: "Asia/Yekaterinburg"))
        clock.now = now.addingTimeInterval(31)
        let first = try await service.reconcile(at: clock.now)
        _ = try await service.markDisplayed(occurrenceID: first.pending[0].id)
        let reopened = ReminderService(store: ReminderStore(file: file, now: { clock.now }),
                                       now: { clock.now }, timeZone: { zone })
        let second = try await reopened.reconcile(at: clock.now)
        return first.pending.count == 1 && second.pending.isEmpty
    })

    results.append(await schedulerCheck("reminder store concurrent revision has one winner") {
        let root = try schedulerRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = SchedulerClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"), now: { clock.now })
        let service = ReminderService(store: store, now: { clock.now }, timeZone: { zone })
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-13T10:00:00+05:00", timeZone: "Asia/Yekaterinburg"))
        let first = ReminderItem(id: created.item.id, title: "A", dueAt: created.item.dueAt,
                                 timeZoneID: created.item.timeZoneID, createdAt: created.item.createdAt)
        let second = ReminderItem(id: created.item.id, title: "B", dueAt: created.item.dueAt,
                                  timeZoneID: created.item.timeZoneID, createdAt: created.item.createdAt)
        async let a: Result<ReminderItem, Error> = schedulerCapture {
            try await store.update(itemID: created.item.id, expectedRevision: 1,
                                   replacement: first, occurrences: [])
        }
        async let b: Result<ReminderItem, Error> = schedulerCapture {
            try await store.update(itemID: created.item.id, expectedRevision: 1,
                                   replacement: second, occurrences: [])
        }
        let (ra, rb) = await (a, b)
        let successes = [ra, rb].filter { if case .success = $0 { return true }; return false }
        let conflicts = [ra, rb].filter {
            if case .failure(let error) = $0, error as? ReminderStoreError == .conflict { return true }
            return false
        }
        return successes.count == 1 && conflicts.count == 1
    })

    results.append(await schedulerCheck("task notice scheduler deduplicates morning and review") {
        let root = try schedulerRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = SchedulerClock(schedulerDate("2026-11-12T12:01:00+05:00"))
        let taskStore = TaskStore(file: root.appendingPathComponent("tasks.json"), now: { clock.now })
        let taskService = TaskService(store: taskStore, now: { clock.now }, timeZone: { zone })
        _ = try await taskService.add(title: "Задача", date: "2026-11-12", obsidian: nil)
        let box = TaskNoticeBox()
        let stateStore = TaskNoticeStateStore(file: root.appendingPathComponent("state.json"))
        let scheduler = TaskNoticeScheduler(
            service: taskService, obsidian: { nil }, stateStore: stateStore,
            hours: { (12, 23) }, now: { clock.now }, timeZone: { zone }
        ) { notice in
            await box.append(notice)
            return true
        }
        await scheduler.start()
        await scheduler.handle()
        let morning = await box.snapshot()
        clock.now = schedulerDate("2026-11-12T23:01:00+05:00")
        await scheduler.handle()
        let all = await box.snapshot()
        await scheduler.stop()
        return morning.count == 1 && all.count == 2
    })

    return results
}

private func schedulerCapture<T>(_ body: @Sendable () async throws -> T) async -> Result<T, Error> {
    do { return .success(try await body()) }
    catch { return .failure(error) }
}
