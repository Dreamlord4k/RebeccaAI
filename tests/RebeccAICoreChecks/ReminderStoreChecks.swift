import Foundation
import RebeccAICore

private final class ReminderClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private func reminderDate(_ seconds: TimeInterval) -> Date {
    Date(timeIntervalSince1970: seconds)
}

private func reminderItem(id: UUID = UUID(), title: String = "Отчёт", dueAt: Date,
                          isAllDay: Bool = false, allDayDate: String? = nil,
                          revision: Int = 1, status: ReminderStatus = .active,
                          createdAt: Date) -> ReminderItem {
    ReminderItem(id: id, title: title, status: status, dueAt: dueAt, isAllDay: isAllDay,
                 allDayDate: allDayDate, timeZoneID: "Europe/Moscow",
                 createdAt: createdAt, revision: revision)
}

private func reminderOccurrence(item: ReminderItem, fireAt: Date,
                                delivery: ReminderDelivery = .pending,
                                createdAt: Date) -> ReminderOccurrence {
    ReminderOccurrence(itemID: item.id, itemRevision: item.revision, fireAt: fireAt,
                       delivery: delivery, createdAt: createdAt)
}

private func reminderTempRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("RebeccAI-ReminderStore-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func reminderFileBytes(_ url: URL) throws -> Data? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try Data(contentsOf: url)
}

private func reminderCheck(_ name: String, _ body: () async throws -> Bool) async -> (String, Bool) {
    do { return (name, try await body()) }
    catch {
        fputs("reminder store check error (\(name)): \(error)\n", stderr)
        return (name, false)
    }
}

private func reminderCapture<T>(_ body: @Sendable () async throws -> T) async -> Result<T, Error> {
    do { return .success(try await body()) }
    catch { return .failure(error) }
}

func reminderStoreChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let t0 = reminderDate(1_780_000_000)
    let t1 = reminderDate(1_780_003_600)

    results.append(await reminderCheck("reminder store create survives reload") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        let occurrence = reminderOccurrence(item: item, fireAt: t1, createdAt: t0)
        _ = try await store.create(item: item, occurrence: occurrence)
        let reopened = ReminderStore(file: file, now: { clock.now })
        let snapshot = try await reopened.load()
        return snapshot.items == [item] && snapshot.occurrences == [occurrence]
            && snapshot.revision == 1 && snapshot.items.first?.revision == 1
    })

    results.append(await reminderCheck("reminder store update bumps revision and cancels old occurrence") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        let oldOccurrence = reminderOccurrence(item: item, fireAt: t1, createdAt: t0)
        _ = try await store.create(item: item, occurrence: oldOccurrence)
        clock.now = t0.addingTimeInterval(60)
        let movedDue = t1.addingTimeInterval(86_400)
        let replacement = reminderItem(id: item.id, dueAt: movedDue, createdAt: t0)
        let newOccurrence = reminderOccurrence(item: replacement, fireAt: movedDue,
                                               createdAt: clock.now)
        let updated = try await store.update(itemID: item.id, expectedRevision: 1,
                                             replacement: replacement, newOccurrence: newOccurrence)
        let snapshot = try await store.load()
        let old = snapshot.occurrences.first { $0.id == oldOccurrence.id }
        let fresh = snapshot.occurrences.first { $0.id == newOccurrence.id }
        return updated.revision == 2 && updated.dueAt == movedDue
            && old?.delivery == .cancelled && fresh?.delivery == .pending
            && fresh?.itemRevision == 2 && snapshot.items.count == 1
    })

    results.append(await reminderCheck("reminder store stale revision conflicts without a lost write") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        _ = try await store.create(item: item)
        let moved = t1.addingTimeInterval(3_600)
        let first = reminderItem(id: item.id, title: "Первый", dueAt: moved, createdAt: t0)
        let second = reminderItem(id: item.id, title: "Второй", dueAt: moved, createdAt: t0)
        async let a: Result<ReminderItem, Error> = reminderCapture {
            try await store.update(itemID: item.id, expectedRevision: 1, replacement: first)
        }
        async let b: Result<ReminderItem, Error> = reminderCapture {
            try await store.update(itemID: item.id, expectedRevision: 1, replacement: second)
        }
        let (ra, rb) = await (a, b)
        let successes = [ra, rb].filter { if case .success = $0 { return true }; return false }
        let conflicts = [ra, rb].filter {
            if case .failure(let error) = $0, error as? ReminderStoreError == .conflict { return true }
            return false
        }
        let snapshot = try await store.load()
        return successes.count == 1 && conflicts.count == 1
            && snapshot.items.count == 1 && snapshot.items[0].revision == 2
    })

    results.append(await reminderCheck("reminder store duplicate operation id is idempotent") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        let first = try await store.create(item: item, operationID: "op-1", fingerprint: "same")
        let second = try await store.create(item: item, operationID: "op-1", fingerprint: "same")
        let snapshot = try await store.load()
        var differentPayload = false
        do {
            _ = try await store.create(item: reminderItem(title: "Другое", dueAt: t1, createdAt: t0),
                                       operationID: "op-1", fingerprint: "different")
        } catch ReminderStoreError.operationConflict { differentPayload = true }
        let after = try await store.load()
        return first.id == second.id && snapshot.items.count == 1
            && differentPayload && after.items.count == 1
    })

    results.append(await reminderCheck("reminder store complete cancels future occurrence and keeps archive") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        let occurrence = reminderOccurrence(item: item, fireAt: t1, createdAt: t0)
        _ = try await store.create(item: item, occurrence: occurrence)
        clock.now = t0.addingTimeInterval(120)
        let completedAt = clock.now
        let completed = try await store.setStatus(itemID: item.id, expectedRevision: 1, status: .completed)
        clock.now = t0.addingTimeInterval(10 * 365 * 86_400)
        let snapshot = try await store.load()
        let stored = snapshot.item(id: item.id)
        let storedOccurrence = snapshot.occurrence(id: occurrence.id)
        return completed.status == .completed && completed.completedAt == completedAt
            && stored?.status == .completed && storedOccurrence?.delivery == .cancelled
            && snapshot.items.count == 1
    })

    results.append(await reminderCheck("reminder store snooze keeps dueAt and item revision") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        let occurrence = reminderOccurrence(item: item, fireAt: t1, createdAt: t0)
        _ = try await store.create(item: item, occurrence: occurrence)
        clock.now = t1
        let snoozed = try await store.snooze(occurrenceID: occurrence.id,
                                             fireAt: t1.addingTimeInterval(600))
        let snapshot = try await store.load()
        return snoozed.fireAt == t1.addingTimeInterval(600) && snoozed.delivery == .pending
            && snapshot.item(id: item.id)?.dueAt == t1
            && snapshot.item(id: item.id)?.revision == 1
            && snapshot.item(id: item.id)?.status == .active
    })

    results.append(await reminderCheck("reminder store delivery ack is idempotent and ordered") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        let occurrence = reminderOccurrence(item: item, fireAt: t1, createdAt: t0)
        _ = try await store.create(item: item, occurrence: occurrence)
        let displayed = try await store.markDelivery(occurrenceID: occurrence.id, delivery: .displayed)
        let displayedAgain = try await store.markDelivery(occurrenceID: occurrence.id, delivery: .displayed)
        let acknowledged = try await store.markDelivery(occurrenceID: occurrence.id, delivery: .acknowledged)
        return displayed.delivery == .displayed && displayedAgain.delivery == .displayed
            && acknowledged.delivery == .acknowledged
    })

    results.append(await reminderCheck("reminder store corrupt file is preserved") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        try Data("{not-json".utf8).write(to: file)
        let before = try reminderFileBytes(file)
        let store = ReminderStore(file: file)
        var loadFailed = false
        do { _ = try await store.load() } catch ReminderStoreError.corrupt { loadFailed = true }
        var writeFailed = false
        do {
            _ = try await store.create(item: reminderItem(dueAt: t1, createdAt: t0))
        } catch ReminderStoreError.corrupt { writeFailed = true }
        let unchanged = try reminderFileBytes(file) == before
        return loadFailed && writeFailed && unchanged
    })

    results.append(await reminderCheck("reminder store unsupported version is preserved") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let snapshot = ReminderSnapshot(schemaVersion: 2, revision: 1)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshot).write(to: file, options: .atomic)
        let before = try reminderFileBytes(file)
        let store = ReminderStore(file: file)
        var failed = false
        do { _ = try await store.load() }
        catch ReminderStoreError.unsupportedVersion(let version) where version == 2 { failed = true }
        let unchanged = try reminderFileBytes(file) == before
        return failed && unchanged
    })

    results.append(await reminderCheck("reminder store oversized file is preserved") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let oversized = Data(repeating: 0x20, count: ReminderStore.maxFileBytes + 1)
        try oversized.write(to: file)
        let before = try reminderFileBytes(file)
        let store = ReminderStore(file: file)
        var failed = false
        do { _ = try await store.load() } catch ReminderStoreError.corrupt { failed = true }
        let unchanged = try reminderFileBytes(file) == before
        return failed && unchanged
    })

    results.append(await reminderCheck("reminder store unwritable location fails without changing data") {
        let root = try reminderTempRoot(); defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? FileManager.default.removeItem(at: root)
        }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        _ = try await store.create(item: reminderItem(dueAt: t1, createdAt: t0))
        let before = try reminderFileBytes(file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        var failed = false
        do {
            _ = try await store.create(item: reminderItem(title: "Не должно записаться", dueAt: t1, createdAt: t0))
        } catch { failed = true }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let unchanged = try reminderFileBytes(file) == before
        return failed && unchanged
    })

    results.append(await reminderCheck("reminder store limits fail without dropping data") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        _ = try await store.create(item: reminderItem(dueAt: t1, createdAt: t0))
        let before = try reminderFileBytes(file)
        var titleFailed = false
        do {
            _ = try await store.create(item: reminderItem(title: String(repeating: "я", count: 301),
                                                          dueAt: t1, createdAt: t0))
        } catch { titleFailed = true }
        let unchanged = try reminderFileBytes(file) == before
        return titleFailed && unchanged
    })

    results.append(await reminderCheck("reminder store file cap rejects an oversized write") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now }, fileByteLimit: 200)
        var failed = false
        do { _ = try await store.create(item: reminderItem(dueAt: t1, createdAt: t0)) }
        catch ReminderStoreError.limitExceeded { failed = true }
        let unchanged = try reminderFileBytes(file) == nil
        return failed && unchanged
    })

    results.append(await reminderCheck("reminder store item limit is enforced before write") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        var snapshot = ReminderSnapshot()
        for index in 0..<ReminderStore.maxItems {
            snapshot.items.append(reminderItem(title: "Дело \(index)", dueAt: t1, createdAt: t0))
        }
        try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
        let before = try reminderFileBytes(file)
        var failed = false
        do {
            _ = try await store.create(item: reminderItem(title: "Лишнее", dueAt: t1, createdAt: t0))
        } catch ReminderStoreError.limitExceeded { failed = true }
        let unchanged = try reminderFileBytes(file) == before
        return failed && unchanged
    })

    results.append(await reminderCheck("reminder store occurrence limit is enforced before write") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        var snapshot = ReminderSnapshot()
        snapshot.items = [item]
        snapshot.occurrences = (0..<ReminderStore.maxOccurrences).map { _ in
            reminderOccurrence(item: item, fireAt: t1, createdAt: t0)
        }
        try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
        let before = try reminderFileBytes(file)
        let extra = reminderItem(title: "Лишнее", dueAt: t1, createdAt: t0)
        var failed = false
        do {
            _ = try await store.create(item: extra,
                                       occurrence: reminderOccurrence(item: extra, fireAt: t1, createdAt: t0))
        } catch ReminderStoreError.limitExceeded { failed = true }
        let unchanged = try reminderFileBytes(file) == before
        return failed && unchanged
    })

    results.append(await reminderCheck("reminder store operation log is bounded") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let item = reminderItem(dueAt: t1, createdAt: t0)
        var snapshot = ReminderSnapshot()
        snapshot.operations = (0..<ReminderStore.maxOperations).map { index in
            ReminderOperation(operationID: "old-\(index)", fingerprint: "fp", action: "create",
                              itemID: UUID(), itemRevision: 1, createdAt: t0)
        }
        try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
        _ = try await store.create(item: item, operationID: "new", fingerprint: "fp")
        let after = try await store.load()
        return after.operations.count == ReminderStore.maxOperations
            && after.operations.last?.operationID == "new"
            && after.operations.first?.operationID == "old-1"
    })

    results.append(await reminderCheck("reminder store new chat and memory clear do not touch reminders") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let reminderFile = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: reminderFile, now: { clock.now })
        _ = try await store.create(item: reminderItem(dueAt: t1, createdAt: t0))
        let before = try reminderFileBytes(reminderFile)
        let conversations = ConversationStore(root: root.appendingPathComponent("conversations"))
        _ = try await conversations.create()
        let memoryFile = root.appendingPathComponent("memory.json")
        let memory = MemoryStore(file: memoryFile)
        _ = try await memory.save(kind: .fact, text: "контроль", scope: .global, source: .userRequest)
        let memorySnapshot = try await memory.load()
        try await memory.clear(expectedRevision: memorySnapshot.revision)
        let unchanged = try reminderFileBytes(reminderFile) == before
        let remaining = try await store.load()
        return unchanged && remaining.items.count == 1
    })

    results.append(await reminderCheck("reminder store explicit delete removes only that item") {
        let root = try reminderTempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reminders.json")
        let clock = ReminderClock(t0)
        let store = ReminderStore(file: file, now: { clock.now })
        let first = reminderItem(title: "Первый", dueAt: t1, createdAt: t0)
        let second = reminderItem(title: "Второй", dueAt: t1, createdAt: t0)
        _ = try await store.create(item: first)
        _ = try await store.create(item: second)
        try await store.delete(itemID: first.id, expectedRevision: 1)
        let snapshot = try await store.load()
        return snapshot.items.map(\.id) == [second.id]
    })

    return results
}
