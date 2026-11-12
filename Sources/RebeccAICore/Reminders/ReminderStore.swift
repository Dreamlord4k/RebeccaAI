import Darwin
import Foundation

public extension Notification.Name {
    static let reminderStoreChanged = Notification.Name("RebeccAI.ReminderStoreChanged")
}

/// Durable local repository for D1. It owns persistence, snapshot/item
/// revisions, stable occurrence IDs and operation-idempotency records.
/// Authorization and date semantics belong to `ReminderService`/Runner.
public actor ReminderStore {
    public static let maxItems = 1_000
    public static let maxOccurrences = 1_000
    public static let maxOperations = 512
    public static let maxFileBytes = 1024 * 1024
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
    public func create(item: ReminderItem, occurrence: ReminderOccurrence? = nil,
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
            guard !snapshot.items.contains(where: { $0.id == item.id }) else { throw ReminderStoreError.conflict }
            if let occurrence {
                try validate(occurrence: occurrence, item: item)
                guard snapshot.occurrences.count < Self.maxOccurrences else { throw ReminderStoreError.limitExceeded }
            }
            snapshot.items.append(item)
            if let occurrence { snapshot.occurrences.append(occurrence) }
            try record(operationID: operationID, fingerprint: fingerprint, action: "create",
                       item: item, occurrenceID: occurrence?.id, in: &snapshot)
            try commit(&snapshot)
            return item
        }
    }

    /// Reschedules an active/overdue item. All pending/displayed occurrences of
    /// the previous revision become cancelled; acknowledged history stays.
    @discardableResult
    public func update(itemID: UUID, expectedRevision: Int?, replacement: ReminderItem,
                       newOccurrence: ReminderOccurrence? = nil,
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
            guard old.status == .active || old.status == .overdue else { throw ReminderStoreError.invalidState }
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
            updated.completedAt = nil
            updated.cancelledAt = nil
            try validate(item: updated)
            for occurrenceIndex in snapshot.occurrences.indices
            where snapshot.occurrences[occurrenceIndex].itemID == old.id
                && (snapshot.occurrences[occurrenceIndex].delivery == .pending
                    || snapshot.occurrences[occurrenceIndex].delivery == .displayed) {
                snapshot.occurrences[occurrenceIndex].delivery = .cancelled
                snapshot.occurrences[occurrenceIndex].updatedAt = timestamp
            }
            if let newOccurrence {
                var occurrence = newOccurrence
                occurrence.itemID = old.id
                occurrence.itemRevision = updated.revision
                try validate(occurrence: occurrence, item: updated)
                guard snapshot.occurrences.count < Self.maxOccurrences else { throw ReminderStoreError.limitExceeded }
                snapshot.occurrences.append(occurrence)
            }
            snapshot.items[index] = updated
            try record(operationID: operationID, fingerprint: fingerprint, action: "update",
                       item: updated, occurrenceID: newOccurrence?.id, in: &snapshot)
            try commit(&snapshot)
            return updated
        }
    }

    @discardableResult
    public func setStatus(itemID: UUID, expectedRevision: Int?, status: ReminderStatus,
                          operationID: String? = nil, fingerprint: String = "") throws -> ReminderItem {
        guard status == .completed || status == .cancelled else { throw ReminderStoreError.invalidState }
        return try locked {
            var snapshot = try read()
            if let replay = try replay(snapshot: snapshot, operationID: operationID, fingerprint: fingerprint) {
                guard let existing = snapshot.item(id: replay.itemID) else { throw ReminderStoreError.notFound }
                return existing
            }
            guard let index = snapshot.items.firstIndex(where: { $0.id == itemID }) else {
                throw ReminderStoreError.notFound
            }
            let old = snapshot.items[index]
            guard old.status == .active || old.status == .overdue else { throw ReminderStoreError.invalidState }
            if let expectedRevision, expectedRevision != old.revision { throw ReminderStoreError.conflict }
            let timestamp = now()
            var updated = old
            updated.status = status
            updated.updatedAt = timestamp
            updated.revision = old.revision + 1
            if status == .completed {
                updated.completedAt = timestamp
                updated.cancelledAt = nil
            } else {
                updated.cancelledAt = timestamp
                updated.completedAt = nil
            }
            for occurrenceIndex in snapshot.occurrences.indices
            where snapshot.occurrences[occurrenceIndex].itemID == old.id
                && (snapshot.occurrences[occurrenceIndex].delivery == .pending
                    || snapshot.occurrences[occurrenceIndex].delivery == .displayed) {
                snapshot.occurrences[occurrenceIndex].delivery = .cancelled
                snapshot.occurrences[occurrenceIndex].updatedAt = timestamp
            }
            snapshot.items[index] = updated
            try record(operationID: operationID, fingerprint: fingerprint, action: status.rawValue,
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
            var updated = old
            updated.fireAt = fireAt
            updated.delivery = .pending
            updated.displayedAt = nil
            updated.snoozedAt = timestamp
            updated.updatedAt = timestamp
            snapshot.occurrences[index] = updated
            guard let item = snapshot.item(id: old.itemID) else { throw ReminderStoreError.corrupt }
            try record(operationID: operationID, fingerprint: fingerprint, action: "snooze",
                       item: item, occurrenceID: occurrenceID, in: &snapshot)
            try commit(&snapshot)
            return updated
        }
    }

    /// Advances active items to overdue at their deadline and returns every
    /// pending occurrence that is due. A newly overdue item gets exactly one
    /// pending miss occurrence; an already shown/acknowledged one is not
    /// recreated. No LLM and no delivery side effects happen here.
    public func reconcile(now timestamp: Date) throws -> ReminderReconcileOutcome {
        guard timestamp.timeIntervalSinceReferenceDate.isFinite else {
            throw ReminderStoreError.corrupt
        }
        return try locked {
            var snapshot = try read()
            var changed = false
            var newlyOverdue = Set<UUID>()
            for index in snapshot.items.indices where snapshot.items[index].status == .active
                && snapshot.items[index].dueAt <= timestamp {
                snapshot.items[index].status = .overdue
                snapshot.items[index].updatedAt = timestamp
                newlyOverdue.insert(snapshot.items[index].id)
                changed = true
            }
            for index in snapshot.items.indices {
                let item = snapshot.items[index]
                guard item.status == .active || item.status == .overdue else { continue }
                let currentOccurrences = snapshot.occurrences.filter {
                    $0.itemID == item.id && $0.itemRevision == item.revision
                }
                let hasPending = currentOccurrences.contains { $0.delivery == .pending }
                let hasSeen = currentOccurrences.contains {
                    $0.delivery == .displayed || $0.delivery == .acknowledged
                }
                let needsMiss = item.status == .overdue
                    && !hasPending
                    && (newlyOverdue.contains(item.id) || !hasSeen)
                if needsMiss {
                    guard snapshot.occurrences.count < Self.maxOccurrences else {
                        throw ReminderStoreError.limitExceeded
                    }
                    snapshot.occurrences.append(ReminderOccurrence(
                        itemID: item.id, itemRevision: item.revision,
                        fireAt: item.dueAt, createdAt: timestamp
                    ))
                    changed = true
                }
            }
            let pending = snapshot.occurrences.filter { occurrence in
                guard occurrence.delivery == .pending, occurrence.fireAt <= timestamp,
                      let item = snapshot.item(id: occurrence.itemID) else { return false }
                return item.status == .active || item.status == .overdue
            }.sorted { $0.fireAt < $1.fireAt }
            let pendingItemIDs = Set(pending.map(\.itemID))
            let overdue = snapshot.items.filter {
                $0.status == .overdue && pendingItemIDs.contains($0.id)
            }.sorted { $0.dueAt < $1.dueAt }
            if changed { try commit(&snapshot) }
            return ReminderReconcileOutcome(pending: pending, overdue: overdue, changed: changed)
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
            guard let allDayDate = item.allDayDate, Self.validDateString(allDayDate) else {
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
              occurrence.fireAt.timeIntervalSinceReferenceDate.isFinite else {
            throw ReminderStoreError.corrupt
        }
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
            guard let snapshot = try? JSONDecoder().decode(ReminderSnapshot.self, from: data) else {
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
        do {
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
        } catch {
            throw error
        }
        guard fsync(fd) == 0 else { throw ReminderStoreError.unavailable(String(cString: strerror(errno))) }
        guard rename(temporary.path, file.path) == 0 else {
            throw ReminderStoreError.unavailable(String(cString: strerror(errno)))
        }
        NotificationCenter.default.post(name: .reminderStoreChanged, object: nil)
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

    private static func validDateString(_ value: String) -> Bool {
        guard value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else {
            return false
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }
}
