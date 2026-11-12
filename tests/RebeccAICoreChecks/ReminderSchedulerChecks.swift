import Foundation
import RebeccAICore

private final class ReminderScheduleClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private actor ReminderWakeBox {
    private(set) var events: [ReminderWake] = []
    func append(_ wake: ReminderWake) { events.append(wake) }
    func snapshot() -> [ReminderWake] { events }
}

private func reminderScheduleDate(_ value: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)!
}

private func reminderScheduleRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("RebeccAI-ReminderSchedule-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func reminderScheduleCheck(_ name: String, _ body: () async throws -> Bool) async -> (String, Bool) {
    do { return (name, try await body()) }
    catch {
        fputs("reminder schedule check error (\(name)): \(error)\n", stderr)
        return (name, false)
    }
}

private func reminderScheduleStore(_ root: URL) -> ReminderStore {
    ReminderStore(file: root.appendingPathComponent("reminders.json"))
}

func reminderSchedulerChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let t0 = reminderScheduleDate("2026-11-12T10:00:00+03:00")

    results.append(await reminderScheduleCheck("reconcile marks overdue with one stable pending occurrence") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        clock.now = reminderScheduleDate("2026-11-12T16:00:00+03:00")
        let first = try await service.reconcile(at: clock.now)
        let second = try await service.reconcile(at: clock.now)
        let snapshot = try await store.load()
        return first.overdue.count == 1 && first.pending.count == 1
            && first.pending[0].id == second.pending[0].id
            && snapshot.item(id: created.item.id)?.status == .overdue
            && snapshot.occurrences.count == 1
    })

    results.append(await reminderScheduleCheck("overdue is archived and can be completed") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        clock.now = reminderScheduleDate("2026-11-12T16:00:00+03:00")
        _ = try await service.reconcile(at: clock.now)
        let upcoming = try await service.list(scope: .upcoming, limit: 20)
        let archive = try await service.list(scope: .archive, limit: 20)
        let completed = try await service.complete(itemID: created.item.id, revision: 1)
        let after = try await service.list(scope: .archive, limit: 20)
        return upcoming.items.isEmpty
            && archive.items.first?.status == .overdue
            && archive.items.first?.status != .completed
            && completed.item.status == .completed
            && after.items.first?.status == .completed
    })

    results.append(await reminderScheduleCheck("displayed miss is not repeated after restart") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        _ = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        clock.now = reminderScheduleDate("2026-11-12T16:00:00+03:00")
        let due = try await service.reconcile(at: clock.now)
        _ = try await store.markDelivery(occurrenceID: due.pending[0].id, delivery: .displayed)
        let restarted = ReminderService(store: reminderScheduleStore(root), now: { clock.now },
                                        timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let after = try await restarted.reconcile(at: clock.now)
        return after.pending.isEmpty && after.overdue.isEmpty
    })

    results.append(await reminderScheduleCheck("crash before display keeps exactly one pending card") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        _ = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        clock.now = reminderScheduleDate("2026-11-12T16:00:00+03:00")
        let first = try await service.reconcile(at: clock.now)
        let restarted = ReminderService(store: reminderScheduleStore(root), now: { clock.now },
                                        timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let second = try await restarted.reconcile(at: clock.now)
        let snapshot = try await reminderScheduleStore(root).load()
        return first.pending.count == 1 && second.pending.count == 1
            && first.pending[0].id == second.pending[0].id
            && snapshot.occurrences.count == 1
    })

    results.append(await reminderScheduleCheck("missed summary groups multiple overdue deadlines") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        _ = try await service.create(ReminderDraft(
            title: "Первое", dueAt: "2026-11-12T12:00:00+03:00", timeZone: "Europe/Moscow"))
        _ = try await service.create(ReminderDraft(
            title: "Второе", dueAt: "2026-11-12T13:00:00+03:00", timeZone: "Europe/Moscow"))
        clock.now = reminderScheduleDate("2026-11-12T16:00:00+03:00")
        let first = try await service.reconcile(at: clock.now)
        let second = try await service.reconcile(at: clock.now)
        let finalSnapshot = try await store.load()
        return first.overdue.map(\.title) == ["Первое", "Второе"]
            && first.pending.count == 2 && second.pending.count == 2
            && finalSnapshot.occurrences.count == 2
    })

    results.append(await reminderScheduleCheck("update complete and cancel remove old occurrences") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let moved = try await service.create(ReminderDraft(
            title: "Перенос", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        _ = try await service.update(itemID: moved.item.id, revision: 1, ReminderDraft(
            title: "Перенос", dueAt: "2026-11-13T15:00:00+03:00", timeZone: "Europe/Moscow"))
        let completed = try await service.create(ReminderDraft(
            title: "Готово", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        _ = try await service.complete(itemID: completed.item.id, revision: 1)
        let cancelled = try await service.create(ReminderDraft(
            title: "Отмена", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        _ = try await service.cancel(itemID: cancelled.item.id, revision: 1)
        clock.now = reminderScheduleDate("2026-11-12T16:00:00+03:00")
        let outcome = try await service.reconcile(at: clock.now)
        let snapshot = try await store.load()
        return outcome.pending.isEmpty && outcome.overdue.isEmpty
            && snapshot.item(id: moved.item.id)?.status == .active
            && snapshot.item(id: completed.item.id)?.status == .completed
            && snapshot.item(id: cancelled.item.id)?.status == .cancelled
    })

    results.append(await reminderScheduleCheck("early reminder does not mark the deadline overdue") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow",
            reminderOffsetMinutes: 60))
        clock.now = reminderScheduleDate("2026-11-12T14:30:00+03:00")
        let early = try await service.reconcile(at: clock.now)
        let activeSnapshot = try await store.load()
        let stillActive = activeSnapshot.item(id: created.item.id)?.status
        clock.now = reminderScheduleDate("2026-11-12T15:00:00+03:00")
        _ = try await store.markDelivery(occurrenceID: early.pending[0].id, delivery: .displayed)
        let due = try await service.reconcile(at: clock.now)
        return early.pending.count == 1 && early.overdue.isEmpty && stillActive == .active
            && due.overdue.count == 1 && due.pending.count == 1
            && due.pending[0].id != early.pending[0].id
    })

    results.append(await reminderScheduleCheck("clock rollback does not silently reopen overdue") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        clock.now = reminderScheduleDate("2026-11-12T16:00:00+03:00")
        _ = try await service.reconcile(at: clock.now)
        clock.now = reminderScheduleDate("2026-11-12T09:00:00+03:00")
        _ = try await service.reconcile(at: clock.now)
        let snapshot = try await store.load()
        return snapshot.item(id: created.item.id)?.status == .overdue
    })

    results.append(await reminderScheduleCheck("next wake chooses the nearest reminder or deadline") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        _ = try await service.create(ReminderDraft(
            title: "Раннее", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow",
            reminderOffsetMinutes: 60))
        _ = try await service.create(ReminderDraft(
            title: "Позже", dueAt: "2026-11-12T18:00:00+03:00", timeZone: "Europe/Moscow"))
        let first = try await service.nextWake(after: t0)
        clock.now = reminderScheduleDate("2026-11-12T14:00:00+03:00")
        let second = try await service.nextWake(after: clock.now)
        return first == reminderScheduleDate("2026-11-12T14:00:00+03:00")
            && second == reminderScheduleDate("2026-11-12T15:00:00+03:00")
    })

    results.append(await reminderScheduleCheck("schedule delay is bounded and never negative") {
        let base = t0
        return ReminderSchedule.delay(until: base.addingTimeInterval(30), now: base) == 30
            && ReminderSchedule.delay(until: base.addingTimeInterval(7_200), now: base) == 3_600
            && ReminderSchedule.delay(until: base.addingTimeInterval(-1), now: base) == 0.05
    })

    results.append(await reminderScheduleCheck("scheduler actor emits one wake without a model") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now },
                                      timeZone: { TimeZone(identifier: "Europe/Moscow")! })
        _ = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T15:00:00+03:00", timeZone: "Europe/Moscow"))
        let box = ReminderWakeBox()
        let scheduler = ReminderScheduler(service: service, now: { clock.now },
                                          onWake: { wake in await box.append(wake) })
        await scheduler.start()
        clock.now = reminderScheduleDate("2026-11-12T16:00:00+03:00")
        await scheduler.handle(.manual)
        let events = await box.snapshot()
        await scheduler.stop()
        return events.count == 1 && events[0].pending.count == 1
            && events[0].overdue.count == 1
    })

    results.append(await reminderScheduleCheck("scheduler one-shot timer fires for a near deadline") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let due = Date().addingTimeInterval(0.8)
        let draft = ReminderDraft(title: "Таймер", dueAt: formatter.string(from: due), timeZone: "UTC")
        _ = try await service.create(draft)
        let box = ReminderWakeBox()
        let scheduler = ReminderScheduler(service: service, onWake: { wake in await box.append(wake) })
        await scheduler.start()
        try? await Task.sleep(for: .seconds(2.5))
        await scheduler.stop()
        let events = await box.snapshot()
        return events.contains { $0.pending.count == 1 }
    })

    results.append(await reminderScheduleCheck("timezone travel keeps stored dueAt absolute") {
        let root = try reminderScheduleRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderScheduleClock(t0)
        let zone = ReminderScheduleBox(TimeZone(identifier: "Europe/Moscow")!)
        let store = reminderScheduleStore(root)
        let service = ReminderService(store: store, now: { clock.now }, timeZone: { zone.value })
        let created = try await service.create(ReminderDraft(
            title: "Встреча", dueAt: "2026-11-20T12:00:00+03:00", timeZone: "Europe/Moscow"))
        zone.value = TimeZone(identifier: "Asia/Tokyo")!
        let list = try await service.list(scope: .upcoming, limit: 20)
        return list.items.first?.dueAt == created.item.dueAt
            && created.item.dueAt == reminderScheduleDate("2026-11-20T09:00:00Z")
    })

    return results
}

private final class ReminderScheduleBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
