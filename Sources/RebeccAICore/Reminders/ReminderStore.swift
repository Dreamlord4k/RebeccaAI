import Darwin
import Foundation

public extension Notification.Name {
    static let reminderStoreChanged = Notification.Name("RebeccAI.ReminderStoreChanged")
}

/// Durable local repository for reminders. It owns persistence, revisions,
/// stable occurrence IDs and operation-idempotency. Tasks live in a separate
/// store/Obsidian bridge.
public actor ReminderStore {
    public static let maxItems = 1_000
    public static let maxOccurrences = 4_000
    public static let maxOperations = 512
    public static let maxFileBytes = 2 * 1024 * 1024
    public static let maxTitleCharacters = 300
    public static let maxOperationIDCharacters = 80

    private let file: URL
    private let now: @Sendable () -> Date
    private let fileByteLimit: Int

    public init(file: URL, now: @escaping @Sendable () -> Date = { Date() },
                fileByteLimit: Int = ReminderStore.maxFileBytes) {
        self.file = file
        self.now = now
        self.fileByteLimit = max(1, fileByteLimit)
    }

    public func load() throws -> ReminderSnapshot {
        try locked { try read() }
    }

    @discardableResult
    public func create(item: ReminderItem, occurrences: [ReminderOccurrence],
                       operationID: String? = nil, fingerprint: String = "") throws -> ReminderItem {
        try locked {
            var snapshot = try read()
            if let replay = try replay(snapshot: snapshot, operationID: operationID, fingerprint: fingerprint) {
                guard let existing = snapshot.item(id: replay.itemID) else { throw ReminderStoreError.notFound }
                return existing
            }
            try validate(item: item)
            guard item.status == .active else { throw ReminderStoreError.invalidState }
            guard snapshot.items.count < Self.maxItems else { throw ReminderStoreError.limitExceeded }
            guard snapshot.occurrences.count + occurrences.count <= Self.maxOccurrences else {
                throw ReminderStoreError.limitExceeded
            }
            guard !snapshot.items.contains(where: { $0.id == item.id }) else { throw ReminderStoreError.conflict }
            for occurrence in occurrences {
                try validate(occurrence: occurrence, item: item)
            }
            snapshot.items.append(item)
            snapshot.occurrences.append(contentsOf: occurrences)
            try record(operationID: operationID, fingerprint: fingerprint, action: "create",
                       item: item, occurrenceID: occurrences.first?.id, in: &snapshot)
            try commit(&snapshot)
            return item
        }
    }

    @discardableResult
    public func update(itemID: UUID, expectedRevision: Int?, replacement: ReminderItem,
                       occurrences: [ReminderOccurrence],
                       operationID: String? = nil, fingerprint: String = "") throws -> ReminderItem {
        try locked {
            var snapshot = try read()
            if let replay = try replay(snapshot: snapshot, operationID: operationID, fingerprint: fingerprint) {
                guard let existing = snapshot.item(id: replay.itemID) else { throw ReminderStoreError.notFound }
                return existing
            }
            guard let index = snapshot.items.firstIndex(where: { $0.id == itemID }) else {
                throw ReminderStoreError.notFound
            }
            let old = snapshot.items[index]
            guard old.status == .active else { throw ReminderStoreError.invalidState }
            if let expectedRevision, expectedRevision != old.revision { throw ReminderStoreError.conflict }
            try validate(title: replacement.title)
            guard TimeZone(identifier: replacement.timeZoneID) != nil else { throw ReminderStoreError.corrupt }
            guard replacement.dueAt.timeIntervalSinceReferenceDate.isFinite else { throw ReminderStoreError.corrupt }
            let timestamp = now()
            var updated = replacement
            updated.id = old.id
            updated.status = .active
            updated.createdAt = old.createdAt
            updated.updatedAt = timestamp
            updated.revision = old.revision + 1
            updated.cancelledAt = nil
            try validate(item: updated)
            for occurrenceIndex in snapshot.occurrences.indices
            where snapshot.occurrences[occurrenceIndex].itemID == old.id
                && (snapshot.occurrences[occurrenceIndex].delivery == .pending
                    || snapshot.occurrences[occurrenceIndex].delivery == .displayed) {
                snapshot.occurrences[occurrenceIndex].delivery = .cancelled
                snapshot.occurrences[occurrenceIndex].updatedAt = timestamp
            }
            guard snapshot.occurrences.count + occurrences.count <= Self.maxOccurrences else {
                throw ReminderStoreError.limitExceeded
            }
            for occurrence in occurrences {
                var value = occurrence
                value.itemID = old.id
                value.itemRevision = updated.revision
                try validate(occurrence: value, item: updated)
                snapshot.occurrences.append(value)
            }
            snapshot.items[index] = updated
            try record(operationID: operationID, fingerprint: fingerprint, action: "update",
                       item: updated, occurrenceID: occurrences.first?.id, in: &snapshot)
            try commit(&snapshot)
            return updated
        }
    }

    @discardableResult
    public func cancel(itemID: UUID, expectedRevision: Int?,
                       operationID: String? = nil, fingerprint: String = "") throws -> ReminderItem {
        try locked {
            var snapshot = try read()
            if let replay = try replay(snapshot: snapshot, operationID: operationID, fingerprint: fingerprint) {
                guard let existing = snapshot.item(id: replay.itemID) else { throw ReminderStoreError.notFound }
                return existing
            }
            guard let index = snapshot.items.firstIndex(where: { $0.id == itemID }) else {
                throw ReminderStoreError.notFound
            }
            let old = snapshot.items[index]
            guard old.status == .active else { throw ReminderStoreError.invalidState }
            if let expectedRevision, expectedRevision != old.revision { throw ReminderStoreError.conflict }
            let timestamp = now()
            var updated = old
            updated.status = .cancelled
            updated.updatedAt = timestamp
            updated.revision = old.revision + 1
            updated.cancelledAt = timestamp
            for occurrenceIndex in snapshot.occurrences.indices
            where snapshot.occurrences[occurrenceIndex].itemID == old.id
                && (snapshot.occurrences[occurrenceIndex].delivery == .pending
                    || snapshot.occurrences[occurrenceIndex].delivery == .displayed) {
                snapshot.occurrences[occurrenceIndex].delivery = .cancelled
                snapshot.occurrences[occurrenceIndex].updatedAt = timestamp
            }
            snapshot.items[index] = updated
            try record(operationID: operationID, fingerprint: fingerprint, action: "cancel",
                       item: updated, occurrenceID: nil, in: &snapshot)
            try commit(&snapshot)
            return updated
        }
    }

    @discardableResult
    public func snooze(occurrenceID: UUID, fireAt: Date, operationID: String? = nil,
                       fingerprint: String = "") throws -> ReminderOccurrence {
        guard fireAt.timeIntervalSinceReferenceDate.isFinite else { throw ReminderStoreError.corrupt }
        return try locked {
            var snapshot = try read()
            if let replay = try replay(snapshot: snapshot, operationID: operationID, fingerprint: fingerprint) {
                guard let id = replay.occurrenceID, let existing = snapshot.occurrence(id: id) else {
                    throw ReminderStoreError.notFound
                }
                return existing
            }
            guard let index = snapshot.occurrences.firstIndex(where: { $0.id == occurrenceID }) else {
                throw ReminderStoreError.notFound
            }
            let old = snapshot.occurrences[index]
            guard old.delivery == .pending || old.delivery == .displayed else {
                throw ReminderStoreError.invalidState
            }
            let timestamp = now()
            guard fireAt > timestamp else { throw ReminderStoreError.invalidState }
            guard let item = snapshot.item(id: old.itemID), item.status == .active else {
                throw ReminderStoreError.invalidState
            }
            var updated = old
            updated.fireAt = fireAt
            updated.delivery = .pending
            updated.displayedAt = nil
            updated.snoozedAt = timestamp
            updated.updatedAt = timestamp
            snapshot.occurrences[index] = updated
            try record(operationID: operationID, fingerprint: fingerprint, action: "snooze",
                       item: item, occurrenceID: occurrenceID, in: &snapshot)
            try commit(&snapshot)
            return updated
        }
    }

    @discardableResult
    public func markDelivery(occurrenceID: UUID, delivery: ReminderDelivery) throws -> ReminderOccurrence {
        try locked {
            var snapshot = try read()
            guard let index = snapshot.occurrences.firstIndex(where: { $0.id == occurrenceID }) else {
                throw ReminderStoreError.notFound
            }
            let old = snapshot.occurrences[index]
            guard old.delivery != .cancelled else { throw ReminderStoreError.invalidState }
            guard delivery == .displayed || delivery == .acknowledged else {
                throw ReminderStoreError.invalidState
            }
            if old.delivery == delivery { return old }
            if delivery == .acknowledged && old.delivery != .displayed {
                throw ReminderStoreError.invalidState
            }
            let timestamp = now()
            var updated = old
            updated.delivery = delivery
            updated.updatedAt = timestamp
            if delivery == .displayed { updated.displayedAt = timestamp }
            snapshot.occurrences[index] = updated
            try commit(&snapshot)
            return updated
        }
    }

    public func delete(itemID: UUID, expectedRevision: Int? = nil) throws {
        try locked {
            var snapshot = try read()
            guard let index = snapshot.items.firstIndex(where: { $0.id == itemID }) else {
                throw ReminderStoreError.notFound
            }
            if let expectedRevision, expectedRevision != snapshot.items[index].revision {
                throw ReminderStoreError.conflict
            }
            snapshot.items.remove(at: index)
            snapshot.occurrences.removeAll { $0.itemID == itemID }
            try commit(&snapshot)
        }
    }

    /// Returns all pending occurrences whose fire time has arrived. D1 reminders
    /// have no completion state; delivery is internal and only prevents repeats.
    public func reconcile(now timestamp: Date) throws -> ReminderReconcileOutcome {
        guard timestamp.timeIntervalSinceReferenceDate.isFinite else {
            throw ReminderStoreError.corrupt
        }
        return try locked {
            let snapshot = try read()
            let pending = snapshot.occurrences.filter { occurrence in
                guard occurrence.delivery == .pending, occurrence.fireAt <= timestamp,
                      let item = snapshot.item(id: occurrence.itemID) else { return false }
                return item.status == .active
            }.sorted { $0.fireAt < $1.fireAt }
            return ReminderReconcileOutcome(pending: pending, next: nextFire(snapshot: snapshot, after: timestamp))
        }
    }

    private func nextFire(snapshot: ReminderSnapshot, after timestamp: Date) -> Date? {
        snapshot.occurrences.compactMap { occurrence -> Date? in
            guard occurrence.delivery == .pending,
                  let item = snapshot.item(id: occurrence.itemID), item.status == .active,
                  occurrence.fireAt > timestamp else { return nil }
            return occurrence.fireAt
        }.min()
    }

    // MARK: - Persistence

    private func replay(snapshot: ReminderSnapshot, operationID: String?,
                        fingerprint: String) throws -> ReminderOperation? {
        guard let operationID, !operationID.isEmpty else { return nil }
        guard operationID.count <= Self.maxOperationIDCharacters else { throw ReminderStoreError.limitExceeded }
        guard !fingerprint.isEmpty else { throw ReminderStoreError.operationConflict }
        guard let existing = snapshot.operations.first(where: { $0.operationID == operationID }) else {
            return nil
        }
        guard existing.fingerprint == fingerprint else { throw ReminderStoreError.operationConflict }
        return existing
    }

    private func record(operationID: String?, fingerprint: String, action: String,
                        item: ReminderItem, occurrenceID: UUID?,
                        in snapshot: inout ReminderSnapshot) throws {
        guard let operationID, !operationID.isEmpty else { return }
        guard operationID.count <= Self.maxOperationIDCharacters else { throw ReminderStoreError.limitExceeded }
        guard !fingerprint.isEmpty else { throw ReminderStoreError.operationConflict }
        snapshot.operations.append(ReminderOperation(
            operationID: operationID, fingerprint: fingerprint, action: action,
            itemID: item.id, itemRevision: item.revision, occurrenceID: occurrenceID,
            createdAt: now()
        ))
        if snapshot.operations.count > Self.maxOperations {
            snapshot.operations.removeFirst(snapshot.operations.count - Self.maxOperations)
        }
    }

    private func validate(item: ReminderItem) throws {
        try validate(title: item.title)
        guard item.revision > 0, TimeZone(identifier: item.timeZoneID) != nil,
              item.dueAt.timeIntervalSinceReferenceDate.isFinite else {
            throw ReminderStoreError.corrupt
        }
        if item.isAllDay {
            guard let allDayDate = item.allDayDate, ReminderDate.validDay(allDayDate) else {
                throw ReminderStoreError.corrupt
            }
        } else if item.allDayDate != nil {
            throw ReminderStoreError.corrupt
        }
    }

    private func validate(title: String) throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Self.maxTitleCharacters,
              !trimmed.contains(where: \.isNewline) else {
            throw ReminderStoreError.limitExceeded
        }
    }

    private func validate(occurrence: ReminderOccurrence, item: ReminderItem) throws {
        guard occurrence.itemID == item.id, occurrence.itemRevision == item.revision,
              occurrence.fireAt.timeIntervalSinceReferenceDate.isFinite,
              occurrence.kind == .early || occurrence.kind == .due else {
            throw ReminderStoreError.corrupt
        }
    }

    private struct LegacyItem: Decodable {
        let id: UUID
        let title: String
        let kind: String?
        let status: String
        let dueAt: Date
        let isAllDay: Bool
        let allDayDate: String?
        let timeZoneID: String
        let createdAt: Date
        let updatedAt: Date
        let revision: Int
        let completedAt: Date?
        let cancelledAt: Date?
    }

    private struct LegacySnapshot: Decodable {
        let schemaVersion: Int
        let revision: Int
        let items: [LegacyItem]
        let occurrences: [ReminderOccurrence]
        let operations: [ReminderOperation]
    }

    private func migrateLegacy(_ data: Data) throws -> ReminderSnapshot? {
        guard let legacy = try? JSONDecoder().decode(LegacySnapshot.self, from: data),
              legacy.schemaVersion == ReminderSnapshot.currentVersion else { return nil }
        var items: [ReminderItem] = []
        var byID: [UUID: ReminderItem] = [:]
        for old in legacy.items {
            let status: ReminderStatus = old.status == "completed" || old.status == "cancelled"
                ? .cancelled : .active
            let item = ReminderItem(id: old.id, title: old.title, status: status,
                                    dueAt: old.dueAt, isAllDay: old.isAllDay,
                                    allDayDate: old.allDayDate, timeZoneID: old.timeZoneID,
                                    createdAt: old.createdAt, updatedAt: old.updatedAt,
                                    revision: old.revision,
                                    cancelledAt: status == .cancelled ? old.cancelledAt : nil)
            items.append(item)
            byID[item.id] = item
        }
        let occurrences = legacy.occurrences.map { occurrence -> ReminderOccurrence in
            var value = occurrence
            if let item = byID[occurrence.itemID] {
                value.kind = occurrence.fireAt < item.dueAt ? .early : .due
            }
            return value
        }
        return ReminderSnapshot(schemaVersion: ReminderSnapshot.currentVersion,
                                revision: legacy.revision, items: items,
                                occurrences: occurrences, operations: legacy.operations)
    }

    private func read() throws -> ReminderSnapshot {
        guard FileManager.default.fileExists(atPath: file.path) else { return ReminderSnapshot() }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            guard let size = attributes[.size] as? NSNumber, size.uint64Value <= UInt64(fileByteLimit) else {
                throw ReminderStoreError.corrupt
            }
            let data = try Data(contentsOf: file)
            guard data.count <= fileByteLimit else { throw ReminderStoreError.corrupt }
            struct Version: Decodable { let schemaVersion: Int }
            guard let version = try? JSONDecoder().decode(Version.self, from: data) else {
                throw ReminderStoreError.corrupt
            }
            guard version.schemaVersion == ReminderSnapshot.currentVersion else {
                throw ReminderStoreError.unsupportedVersion(version.schemaVersion)
            }
            let hasLegacyKind = data.range(of: Data("\"kind\":\"task\"".utf8)) != nil
                || data.range(of: Data("\"kind\":\"event\"".utf8)) != nil
            let snapshot: ReminderSnapshot
            if hasLegacyKind, let migrated = try migrateLegacy(data) {
                snapshot = migrated
            } else if let decoded = try? JSONDecoder().decode(ReminderSnapshot.self, from: data) {
                snapshot = decoded
            } else if let migrated = try migrateLegacy(data) {
                snapshot = migrated
            } else {
                throw ReminderStoreError.corrupt
            }
            try validate(snapshot: snapshot)
            return snapshot
        } catch let error as ReminderStoreError {
            throw error
        } catch {
            throw ReminderStoreError.unavailable(error.localizedDescription)
        }
    }

    private func validate(snapshot: ReminderSnapshot) throws {
        guard snapshot.schemaVersion == ReminderSnapshot.currentVersion, snapshot.revision >= 0,
              snapshot.items.count <= Self.maxItems,
              snapshot.occurrences.count <= Self.maxOccurrences,
              snapshot.operations.count <= Self.maxOperations,
              Set(snapshot.items.map(\.id)).count == snapshot.items.count,
              Set(snapshot.occurrences.map(\.id)).count == snapshot.occurrences.count,
              Set(snapshot.operations.map(\.operationID)).count == snapshot.operations.count else {
            throw ReminderStoreError.corrupt
        }
        var items: [UUID: ReminderItem] = [:]
        for item in snapshot.items {
            try validate(item: item)
            items[item.id] = item
        }
        for occurrence in snapshot.occurrences {
            guard let item = items[occurrence.itemID], item.revision >= occurrence.itemRevision,
                  occurrence.fireAt.timeIntervalSinceReferenceDate.isFinite else {
                throw ReminderStoreError.corrupt
            }
        }
        guard snapshot.operations.allSatisfy({ !$0.operationID.isEmpty && !$0.fingerprint.isEmpty
            && $0.operationID.count <= Self.maxOperationIDCharacters }) else {
            throw ReminderStoreError.corrupt
        }
    }

    private func commit(_ snapshot: inout ReminderSnapshot) throws {
        guard snapshot.revision < Int.max else { throw ReminderStoreError.limitExceeded }
        snapshot.revision += 1
        snapshot.schemaVersion = ReminderSnapshot.currentVersion
        try validate(snapshot: snapshot)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)
        guard data.count <= fileByteLimit else { throw ReminderStoreError.limitExceeded }
        let directory = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            throw ReminderStoreError.unavailable(error.localizedDescription)
        }
        let temporary = directory.appendingPathComponent(".reminders-\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw ReminderStoreError.unavailable(String(cString: strerror(errno))) }
        defer { _ = close(fd); _ = unlink(temporary.path) }
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else {
                    throw ReminderStoreError.unavailable(String(cString: strerror(errno)))
                }
                offset += count
            }
        }
        guard fsync(fd) == 0 else { throw ReminderStoreError.unavailable(String(cString: strerror(errno))) }
        guard rename(temporary.path, file.path) == 0 else {
            throw ReminderStoreError.unavailable(String(cString: strerror(errno)))
        }
        NotificationCenter.default.post(name: .reminderStoreChanged, object: nil)
        let dirfd = open(file.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        if dirfd >= 0 {
            _ = fsync(dirfd)
            _ = close(dirfd)
        }
    }

    private func locked<T>(_ body: () throws -> T) throws -> T {
        let directory = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            throw ReminderStoreError.unavailable(error.localizedDescription)
        }
        let lockPath = file.path + ".lock"
        let fd = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw ReminderStoreError.lockFailed }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw ReminderStoreError.lockFailed }
        defer { _ = flock(fd, LOCK_UN) }
        return try body()
    }
}
