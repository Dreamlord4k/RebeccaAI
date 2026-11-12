import Foundation

public struct ReminderDraft: Sendable {
    public var title: String?
    public var kind: ReminderKind?
    public var dueAt: String?
    public var dueDate: String?
    public var timeZone: String?
    public var reminderTime: String?
    public var reminderOffsetMinutes: Int?

    public init(title: String? = nil, kind: ReminderKind? = nil, dueAt: String? = nil,
                dueDate: String? = nil, timeZone: String? = nil, reminderTime: String? = nil,
                reminderOffsetMinutes: Int? = nil) {
        self.title = title
        self.kind = kind
        self.dueAt = dueAt
        self.dueDate = dueDate
        self.timeZone = timeZone
        self.reminderTime = reminderTime
        self.reminderOffsetMinutes = reminderOffsetMinutes
    }
}

public struct ReminderTarget: Equatable, Sendable {
    public let itemID: UUID
    public let revision: Int
    public let title: String

    public init(itemID: UUID, revision: Int, title: String) {
        self.itemID = itemID
        self.revision = revision
        self.title = title
    }

    public init(item: ReminderItem) {
        self.init(itemID: item.id, revision: item.revision, title: item.title)
    }
}

public enum ReminderListScope: String, Codable, Sendable, CaseIterable {
    case upcoming, archive
}

public struct ReminderListResult: Sendable {
    public let items: [ReminderItem]
    public let total: Int
    public let rangeText: String
    public let scope: ReminderListScope

    public init(items: [ReminderItem], total: Int, rangeText: String, scope: ReminderListScope) {
        self.items = items
        self.total = total
        self.rangeText = rangeText
        self.scope = scope
    }
}

public struct ReminderMutationResult: Sendable {
    public let item: ReminderItem
    public let occurrence: ReminderOccurrence?

    public init(item: ReminderItem, occurrence: ReminderOccurrence?) {
        self.item = item
        self.occurrence = occurrence
    }
}

public enum ReminderServiceError: Error, LocalizedError, Equatable {
    case missingTitle
    case missingDue
    case conflictingDue
    case invalidReminderOffset
    case missingItem
    case invalidSnooze
    case unsupportedAction(String)

    public var errorDescription: String? {
        switch self {
        case .missingTitle: "Нужно название напоминания."
        case .missingDue: "Нужна дата и время дедлайна."
        case .conflictingDue: "Укажи либо дату со временем, либо дату без времени, но не оба варианта."
        case .invalidReminderOffset: "Сдвиг напоминания должен быть от 0 до 10080 минут."
        case .missingItem: "Не указано, какое напоминание изменить."
        case .invalidSnooze: "Отложить можно только ожидающее напоминание; укажи ItemID из списка."
        case .unsupportedAction(let action): "Неизвестное действие напоминания: \(action)."
        }
    }
}

/// Shared D1 operations. Authorization stays in Runner/R1; this type only
/// validates calendar semantics and mutates the durable store.
public struct ReminderService: Sendable {
    private let store: ReminderStore
    private let now: @Sendable () -> Date
    private let fallbackTimeZone: @Sendable () -> TimeZone

    public init(store: ReminderStore, now: @escaping @Sendable () -> Date = { Date() },
                timeZone: @escaping @Sendable () -> TimeZone = { .current }) {
        self.store = store
        self.now = now
        self.fallbackTimeZone = timeZone
    }

    public func list(scope: ReminderListScope = .upcoming, from: Date? = nil,
                     to: Date? = nil, limit: Int = 20) async throws -> ReminderListResult {
        let timestamp = now()
        let zone = fallbackTimeZone()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let startOfToday = calendar.startOfDay(for: timestamp)
        let defaultEnd = calendar.date(byAdding: .day, value: 14, to: startOfToday) ?? timestamp
        let lower = from ?? (scope == .upcoming ? timestamp : nil)
        let upper = to ?? (scope == .upcoming ? defaultEnd : nil)
        let snapshot = try await store.load()
        let filtered = snapshot.items.filter { item in
            if scope == .upcoming {
                guard item.status == .active else { return false }
            } else {
                guard item.status.isArchive else { return false }
            }
            if let lower, item.dueAt < lower { return false }
            if let upper, item.dueAt >= upper { return false }
            return true
        }.sorted {
            scope == .upcoming ? $0.dueAt < $1.dueAt : $0.dueAt > $1.dueAt
        }
        let boundedLimit = min(50, max(1, limit))
        let range: String
        if scope == .upcoming {
            let lowerText = ReminderDate.localDate(lower ?? timestamp, timeZone: zone)
            let upperText = ReminderDate.localDate(upper ?? defaultEnd, timeZone: zone)
            range = "\(lowerText) — \(upperText), ближайшие 14 календарных дней"
        } else {
            range = "архив: просроченные, выполненные и отменённые"
        }
        return ReminderListResult(items: Array(filtered.prefix(boundedLimit)),
                                  total: filtered.count, rangeText: range, scope: scope)
    }

    public func create(_ draft: ReminderDraft, operationID: String? = nil,
                       fingerprint: String = "") async throws -> ReminderMutationResult {
        guard let title = draft.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            throw ReminderServiceError.missingTitle
        }
        let timestamp = now()
        let zone = try ReminderDate.timeZone(draft.timeZone, fallback: fallbackTimeZone())
        let resolved = try resolveDue(draft, timeZone: zone, now: timestamp, current: nil)
        let item = ReminderItem(title: title, kind: draft.kind ?? .task, status: .active,
                                dueAt: resolved.dueAt, isAllDay: resolved.isAllDay,
                                allDayDate: resolved.allDayDate, timeZoneID: zone.identifier,
                                createdAt: timestamp)
        let occurrence = ReminderOccurrence(itemID: item.id, itemRevision: item.revision,
                                            fireAt: resolved.fireAt, createdAt: timestamp)
        let created = try await store.create(item: item, occurrence: occurrence,
                                             operationID: operationID, fingerprint: fingerprint)
        return ReminderMutationResult(item: created, occurrence: occurrence)
    }

    public func update(itemID: UUID, revision: Int?, _ draft: ReminderDraft,
                       operationID: String? = nil, fingerprint: String = "") async throws -> ReminderMutationResult {
        let snapshot = try await store.load()
        guard let current = snapshot.item(id: itemID) else { throw ReminderServiceError.missingItem }
        if let revision, revision != current.revision { throw ReminderStoreError.conflict }
        let timestamp = now()
        let zone = try ReminderDate.timeZone(draft.timeZone ?? current.timeZoneID,
                                             fallback: fallbackTimeZone())
        let title = try resolvedTitle(draft, current: current)
        let currentOccurrence = snapshot.occurrences
            .filter { $0.itemID == current.id && ($0.delivery == .pending || $0.delivery == .displayed) }
            .sorted { $0.fireAt > $1.fireAt }
            .first
        let resolved = try resolveDue(draft, timeZone: zone, now: timestamp, current: current,
                                      currentFireAt: currentOccurrence?.fireAt)
        let replacement = ReminderItem(id: current.id, title: title,
                                       kind: draft.kind ?? current.kind, status: .active,
                                       dueAt: resolved.dueAt, isAllDay: resolved.isAllDay,
                                       allDayDate: resolved.allDayDate, timeZoneID: zone.identifier,
                                       createdAt: current.createdAt, updatedAt: timestamp,
                                       revision: current.revision + 1)
        let occurrence = ReminderOccurrence(itemID: current.id, itemRevision: replacement.revision,
                                            fireAt: resolved.fireAt, createdAt: timestamp)
        let updated = try await store.update(itemID: current.id, expectedRevision: revision,
                                             replacement: replacement, newOccurrence: occurrence,
                                             operationID: operationID, fingerprint: fingerprint)
        return ReminderMutationResult(item: updated, occurrence: occurrence)
    }

    public func complete(itemID: UUID, revision: Int?, operationID: String? = nil,
                         fingerprint: String = "") async throws -> ReminderMutationResult {
        let snapshot = try await store.load()
        guard let current = snapshot.item(id: itemID) else { throw ReminderServiceError.missingItem }
        let item = try await store.setStatus(itemID: itemID, expectedRevision: revision,
                                             status: .completed, operationID: operationID,
                                             fingerprint: fingerprint)
        return ReminderMutationResult(item: item, occurrence: latestOccurrence(for: current.id, in: snapshot))
    }

    public func cancel(itemID: UUID, revision: Int?, operationID: String? = nil,
                       fingerprint: String = "") async throws -> ReminderMutationResult {
        let snapshot = try await store.load()
        guard let current = snapshot.item(id: itemID) else { throw ReminderServiceError.missingItem }
        let item = try await store.setStatus(itemID: itemID, expectedRevision: revision,
                                             status: .cancelled, operationID: operationID,
                                             fingerprint: fingerprint)
        return ReminderMutationResult(item: item, occurrence: latestOccurrence(for: current.id, in: snapshot))
    }

    public func snooze(itemID: UUID, minutes: Int, operationID: String? = nil,
                       fingerprint: String = "") async throws -> ReminderMutationResult {
        guard (1...10_080).contains(minutes) else { throw ReminderServiceError.invalidSnooze }
        let snapshot = try await store.load()
        guard let item = snapshot.item(id: itemID) else { throw ReminderServiceError.missingItem }
        guard let occurrence = snapshot.occurrences
            .filter({ $0.itemID == itemID && ($0.delivery == .pending || $0.delivery == .displayed) })
            .sorted(by: { $0.fireAt > $1.fireAt })
            .first else {
            throw ReminderServiceError.invalidSnooze
        }
        let timestamp = now()
        let fireAt = timestamp.addingTimeInterval(TimeInterval(minutes * 60))
        let snoozed = try await store.snooze(occurrenceID: occurrence.id, fireAt: fireAt,
                                             operationID: operationID, fingerprint: fingerprint)
        return ReminderMutationResult(item: item, occurrence: snoozed)
    }

    public func target(itemID: UUID) async throws -> ReminderTarget? {
        let snapshot = try await store.load()
        return snapshot.item(id: itemID).map(ReminderTarget.init(item:))
    }

    public func item(itemID: UUID) async throws -> ReminderItem? {
        try await store.load().item(id: itemID)
    }

    /// Explicit archive deletion. It is not offered to the model in D1; the
    /// center list calls it only after a user confirmation.
    public func delete(itemID: UUID, revision: Int) async throws {
        try await store.delete(itemID: itemID, expectedRevision: revision)
    }

    public func reconcile(at timestamp: Date = Date()) async throws -> ReminderReconcileOutcome {
        try await store.reconcile(now: timestamp)
    }

    @discardableResult
    public func markDisplayed(occurrenceID: UUID) async throws -> ReminderOccurrence {
        try await store.markDelivery(occurrenceID: occurrenceID, delivery: .displayed)
    }

    @discardableResult
    public func markAcknowledged(occurrenceID: UUID) async throws -> ReminderOccurrence {
        try await store.markDelivery(occurrenceID: occurrenceID, delivery: .acknowledged)
    }

    /// Earliest future reason to wake: a pending reminder fire time or an
    /// active deadline. Pending occurrences already due are excluded so a
    /// presentation failure cannot create a tight loop; launch/wake reconcile
    /// retries them with the same stable occurrence id.
    public func nextWake(after timestamp: Date) async throws -> Date? {
        let snapshot = try await store.load()
        var candidates: [Date] = []
        for item in snapshot.items {
            guard item.status == .active || item.status == .overdue else { continue }
            if item.status == .active, item.dueAt > timestamp { candidates.append(item.dueAt) }
            for occurrence in snapshot.occurrences
            where occurrence.itemID == item.id && occurrence.delivery == .pending
                && occurrence.fireAt > timestamp {
                candidates.append(occurrence.fireAt)
            }
        }
        return candidates.min()
    }

    private struct ResolvedDue {
        let dueAt: Date
        let fireAt: Date
        let isAllDay: Bool
        let allDayDate: String?
    }

    private func resolveDue(_ draft: ReminderDraft, timeZone: TimeZone,
                            now timestamp: Date, current: ReminderItem?,
                            currentFireAt: Date? = nil) throws -> ResolvedDue {
        let hasTimed = draft.dueAt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let hasAllDay = draft.dueDate?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        if hasTimed && hasAllDay { throw ReminderServiceError.conflictingDue }
        if !hasTimed && !hasAllDay {
            guard let current else { throw ReminderServiceError.missingDue }
            guard current.dueAt > timestamp else { throw ReminderDateError.pastDue }
            let fireAt = currentFireAt ?? current.dueAt
            guard fireAt > timestamp else { throw ReminderDateError.pastReminder }
            return ResolvedDue(dueAt: current.dueAt, fireAt: fireAt,
                               isAllDay: current.isAllDay, allDayDate: current.allDayDate)
        }
        if let dueAt = draft.dueAt, hasTimed {
            let due = try ReminderDate.timed(dueAt, timeZone: timeZone, now: timestamp)
            guard due > timestamp else { throw ReminderDateError.pastDue }
            let offset = draft.reminderOffsetMinutes ?? 0
            guard (0...10_080).contains(offset) else { throw ReminderServiceError.invalidReminderOffset }
            let fireAt = due.addingTimeInterval(-TimeInterval(offset * 60))
            guard fireAt > timestamp else { throw ReminderDateError.pastReminder }
            return ResolvedDue(dueAt: due, fireAt: fireAt, isAllDay: false, allDayDate: nil)
        }
        guard let dueDate = draft.dueDate, hasAllDay else { throw ReminderServiceError.missingDue }
        guard draft.reminderOffsetMinutes == nil else { throw ReminderServiceError.invalidReminderOffset }
        guard let reminderTime = draft.reminderTime, !reminderTime.isEmpty else {
            throw ReminderDateError.missingReminderTime
        }
        let resolved = try ReminderDate.allDay(date: dueDate, reminderTime: reminderTime, timeZone: timeZone)
        guard resolved.dueAt > timestamp, resolved.fireAt > timestamp else {
            throw ReminderDateError.pastReminder
        }
        return ResolvedDue(dueAt: resolved.dueAt, fireAt: resolved.fireAt,
                           isAllDay: true, allDayDate: dueDate)
    }

    private func resolvedTitle(_ draft: ReminderDraft, current: ReminderItem) throws -> String {
        let raw = draft.title ?? current.title
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw ReminderServiceError.missingTitle }
        return title
    }

    private func latestOccurrence(for itemID: UUID, in snapshot: ReminderSnapshot) -> ReminderOccurrence? {
        snapshot.occurrences.filter { $0.itemID == itemID }
            .sorted { $0.updatedAt > $1.updatedAt }
            .first
    }
}
