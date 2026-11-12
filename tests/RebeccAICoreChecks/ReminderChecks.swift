import Foundation
import RebeccAICore

private final class ReminderCheckClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private func reminderCheckDate(_ value: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)!
}

private func reminderCheckRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("RebeccAI-Reminders-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func reminderCheck(_ name: String, _ body: () async throws -> Bool) async -> (String, Bool) {
    do { return (name, try await body()) }
    catch {
        fputs("reminder check error (\(name)): \(error)\n", stderr)
        return (name, false)
    }
}

private func reminderService(_ root: URL, clock: ReminderCheckClock,
                             zone: TimeZone = TimeZone(identifier: "Asia/Yekaterinburg")!) -> ReminderService {
    ReminderService(store: ReminderStore(file: root.appendingPathComponent("reminders.json"),
                                         now: { clock.now }),
                    now: { clock.now }, timeZone: { zone })
}

func reminderChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let now = reminderCheckDate("2026-11-12T10:00:00+05:00")
    let zone = TimeZone(identifier: "Asia/Yekaterinburg")!

    results.append(await reminderCheck("reminder planner uses the lead-time table") {
        let five = ReminderPlanner.plan(dueAt: now.addingTimeInterval(5 * 60), isAllDay: false,
                                        timeZone: zone, now: now)
        let thirty = ReminderPlanner.plan(dueAt: now.addingTimeInterval(30 * 60), isAllDay: false,
                                          timeZone: zone, now: now)
        let threeHours = ReminderPlanner.plan(dueAt: now.addingTimeInterval(3 * 3600), isAllDay: false,
                                              timeZone: zone, now: now)
        let threeDays = ReminderPlanner.plan(dueAt: now.addingTimeInterval(3 * 86400), isAllDay: false,
                                             timeZone: zone, now: now)
        return five.map(\.kind) == [.due]
            && thirty.map(\.kind) == [.early, .due]
            && threeHours.map(\.kind) == [.early, .due]
            && threeDays.map(\.kind) == [.early, .due]
            && thirty.first?.fireAt == now.addingTimeInterval(25 * 60)
            && threeHours.first?.fireAt == now.addingTimeInterval(2 * 3600 + 45 * 60)
            && threeDays.first?.fireAt == reminderCheckDate("2026-11-14T12:00:00+05:00")
    })

    results.append(await reminderCheck("all-day reminder plan is noon before, 23:45 and 23:59") {
        let due = reminderCheckDate("2026-11-20T23:59:00+05:00")
        let plan = ReminderPlanner.plan(dueAt: due, isAllDay: true, timeZone: zone, now: now)
        return plan.count == 3
            && plan.map(\.fireAt) == [
                reminderCheckDate("2026-11-19T12:00:00+05:00"),
                reminderCheckDate("2026-11-20T23:45:00+05:00"),
                due,
            ]
    })

    results.append(await reminderCheck("DST day uses local noon, not start plus 12 hours") {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let base = reminderCheckDate("2026-03-27T10:00:00+01:00")
        let due = reminderCheckDate("2026-03-30T15:00:00+02:00")
        let plan = ReminderPlanner.plan(dueAt: due, isAllDay: false, timeZone: berlin, now: base)
        guard let early = plan.first(where: { $0.kind == .early }) else { return false }
        return ReminderDate.localDateTime(early.fireAt, timeZone: berlin) == "2026-03-29 12:00"
    })

    results.append(await reminderCheck("task retention boundary is seven calendar days") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("tasks.json")
        let clock = ReminderCheckClock(now)
        let store = TaskStore(file: file, now: { clock.now })
        _ = try await store.add(title: "Шесть", date: "2026-11-06")
        _ = try await store.add(title: "Семь", date: "2026-11-05")
        _ = try await store.add(title: "Восемь", date: "2026-11-04")
        let six = try await store.list(date: "2026-11-06")
        let seven = try await store.list(date: "2026-11-05")
        let eight = try await store.list(date: "2026-11-04")
        return six.count == 1 && seven.isEmpty && eight.isEmpty
    })

    results.append(await reminderCheck("task notice planner accepts custom hours") {
        let task = TaskItem(id: "1", title: "A", date: "2026-11-12", isCompleted: false,
                            order: 1, source: .local)
        let morning = TaskNoticePlanner.plan(
            now: reminderCheckDate("2026-11-12T09:01:00+05:00"), timeZone: zone,
            tasksByDate: ["2026-11-12": [task]], state: TaskNoticeState(),
            morningHour: 9, reviewHour: 18
        )
        let review = TaskNoticePlanner.plan(
            now: reminderCheckDate("2026-11-12T18:01:00+05:00"), timeZone: zone,
            tasksByDate: ["2026-11-12": [task]], state: TaskNoticeState(),
            morningHour: 9, reviewHour: 18
        )
        return morning.notices.contains { $0.kind == .morning }
            && review.notices.contains { $0.kind == .review }
    })

    results.append(await reminderCheck("reminder intent does not authorize a question") {
        ReminderIntent.parse("Ты напомнила мне?").isEmpty
            && ReminderIntent.parse("Напомни завтра в 9").contains(.create)
            && ReminderIntent.parse("Создай напоминание на завтра").contains(.create)
    })

    results.append(await reminderCheck("seconds relative duration is accepted") {
        let due = try ReminderDate.timed("30 seconds", timeZone: zone, now: now)
        let dueRu = try ReminderDate.timed("через 30 секунд", timeZone: zone, now: now)
        return due.timeIntervalSince(now) == 30 && dueRu.timeIntervalSince(now) == 30
    })

    results.append(await reminderCheck("reminder plan skips past early notifications") {
        let due = now.addingTimeInterval(3 * 60)
        let plan = ReminderPlanner.plan(dueAt: due, isAllDay: false, timeZone: zone, now: now)
        return plan.count == 1 && plan[0].kind == .due
    })

    results.append(await reminderCheck("service creates reminder with plan and lists it") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderCheckClock(now)
        let service = reminderService(root, clock: clock)
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T10:30:00+05:00",
            timeZone: "Asia/Yekaterinburg"))
        let list = try await service.list(limit: 20)
        return created.occurrences.map(\.kind) == [.early, .due]
            && created.urgency == .short
            && list.items.map(\.id) == [created.item.id]
    })

    results.append(await reminderCheck("service update replaces occurrences and cancels old ones") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderCheckClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now }, timeZone: { zone })
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T10:30:00+05:00",
            timeZone: "Asia/Yekaterinburg"))
        let oldIDs = created.occurrences.map(\.id)
        let updated = try await service.update(itemID: created.item.id, revision: 1, ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-13T10:30:00+05:00",
            timeZone: "Asia/Yekaterinburg"))
        let snapshot = try await store.load()
        return updated.item.revision == 2
            && oldIDs.allSatisfy { id in snapshot.occurrence(id: id)?.delivery == .cancelled }
            && updated.occurrences.count == 2
    })

    results.append(await reminderCheck("reminder reconcile is idempotent after display") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderCheckClock(now)
        let service = reminderService(root, clock: clock)
        _ = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T10:05:00+05:00",
            timeZone: "Asia/Yekaterinburg"))
        clock.now = reminderCheckDate("2026-11-12T10:05:01+05:00")
        let first = try await service.reconcile(at: clock.now)
        _ = try await service.markDisplayed(occurrenceID: first.pending[0].id)
        let second = try await service.reconcile(at: clock.now)
        return first.pending.count == 1 && first.pending[0].kind == .due
            && second.pending.isEmpty
    })

    results.append(await reminderCheck("snooze moves only the nearest occurrence") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderCheckClock(now)
        let service = reminderService(root, clock: clock)
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T10:30:00+05:00",
            timeZone: "Asia/Yekaterinburg"))
        clock.now = now.addingTimeInterval(60)
        let snoozed = try await service.snooze(itemID: created.item.id, minutes: 10)
        return snoozed.occurrences.count == 1
            && snoozed.occurrences[0].kind == .early
            && snoozed.occurrences[0].fireAt == clock.now.addingTimeInterval(600)
            && snoozed.item.dueAt == created.item.dueAt
    })

    results.append(await reminderCheck("cancel removes reminder from upcoming list") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderCheckClock(now)
        let store = ReminderStore(file: root.appendingPathComponent("reminders.json"))
        let service = ReminderService(store: store, now: { clock.now }, timeZone: { zone })
        let created = try await service.create(ReminderDraft(
            title: "Отчёт", dueAt: "2026-11-12T10:30:00+05:00",
            timeZone: "Asia/Yekaterinburg"))
        _ = try await service.cancel(itemID: created.item.id, revision: 1)
        let list = try await service.list(limit: 20)
        let snapshot = try await store.load()
        return list.items.isEmpty
            && snapshot.item(id: created.item.id)?.status == .cancelled
            && snapshot.occurrences.allSatisfy { $0.delivery == .cancelled }
    })

    results.append(await reminderCheck("reminder operation id is idempotent") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderCheckClock(now)
        let service = reminderService(root, clock: clock)
        let draft = ReminderDraft(title: "Отчёт", dueAt: "2026-11-12T10:30:00+05:00",
                                  timeZone: "Asia/Yekaterinburg")
        let first = try await service.create(draft, operationID: "op", fingerprint: "same")
        let second = try await service.create(draft, operationID: "op", fingerprint: "same")
        let list = try await service.list(limit: 20)
        return first.item.id == second.item.id && list.items.count == 1
    })

    results.append(await reminderCheck("reminder list is sorted and past reminders disappear") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let clock = ReminderCheckClock(now)
        let service = reminderService(root, clock: clock)
        _ = try await service.create(ReminderDraft(title: "Позже", dueAt: "2026-11-13T10:00:00+05:00",
                                                   timeZone: "Asia/Yekaterinburg"))
        _ = try await service.create(ReminderDraft(title: "Раньше", dueAt: "2026-11-12T11:00:00+05:00",
                                                   timeZone: "Asia/Yekaterinburg"))
        let first = try await service.list(limit: 20)
        clock.now = reminderCheckDate("2026-11-12T12:00:00+05:00")
        let second = try await service.list(limit: 20)
        return first.items.map(\.title) == ["Раньше", "Позже"]
            && second.items.map(\.title) == ["Позже"]
    })

    results.append(await reminderCheck("legacy D1 reminder store migrates without loss") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let id = UUID()
        let occ = UUID()
        let due = now.addingTimeInterval(3600)
        let old: [String: Any] = [
            "schemaVersion": 1, "revision": 1,
            "items": [[
                "id": id.uuidString, "title": "Старое", "kind": "task", "status": "active",
                "dueAt": due.timeIntervalSinceReferenceDate, "isAllDay": false,
                "timeZoneID": "Asia/Yekaterinburg",
                "createdAt": now.timeIntervalSinceReferenceDate,
                "updatedAt": now.timeIntervalSinceReferenceDate,
                "revision": 1, "completedAt": NSNull(), "cancelledAt": NSNull(),
            ]],
            "occurrences": [[
                "id": occ.uuidString, "itemID": id.uuidString, "itemRevision": 1,
                "fireAt": due.addingTimeInterval(-300).timeIntervalSinceReferenceDate,
                "delivery": "pending",
                "createdAt": now.timeIntervalSinceReferenceDate,
                "updatedAt": now.timeIntervalSinceReferenceDate,
                "displayedAt": NSNull(), "snoozedAt": NSNull(),
            ]],
            "operations": [],
        ]
        try JSONSerialization.data(withJSONObject: old).write(to: file)
        let store = ReminderStore(file: file)
        let snapshot = try await store.load()
        return snapshot.items.count == 1
            && snapshot.items[0].status == .active
            && snapshot.occurrences.count == 1
            && snapshot.occurrences[0].kind == .early
    })

    results.append(await reminderCheck("reminder store corrupt file is preserved") {
        let root = try reminderCheckRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        try Data("{bad".utf8).write(to: file)
        let before = try Data(contentsOf: file)
        let store = ReminderStore(file: file)
        var failed = false
        do { _ = try await store.load() } catch ReminderStoreError.corrupt { failed = true }
        let unchanged = try Data(contentsOf: file) == before
        return failed && unchanged
    })

    return results
}
