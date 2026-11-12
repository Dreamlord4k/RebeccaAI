import Foundation

public struct ReminderDraft: Sendable {
    public var title: String?
    public var dueAt: String?
    public var dueDate: String?
    public var timeZone: String?

    public init(title: String? = nil, dueAt: String? = nil,
                dueDate: String? = nil, timeZone: String? = nil) {
        self.title = title
        self.dueAt = dueAt
        self.dueDate = dueDate
        self.timeZone = timeZone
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

public struct ReminderListResult: Sendable {
    public let items: [ReminderItem]
    public let total: Int
    public let message: String

    public init(items: [ReminderItem], total: Int, message: String) {
        self.items = items
        self.total = total
        self.message = message
    }
}

public struct ReminderMutationResult: Sendable {
    public let item: ReminderItem
    public let occurrences: [ReminderOccurrence]
    public let urgency: ReminderUrgency

    public init(item: ReminderItem, occurrences: [ReminderOccurrence], urgency: ReminderUrgency) {
        self.item = item
        self.occurrences = occurrences
        self.urgency = urgency
    }
}

public enum ReminderServiceError: Error, LocalizedError, Equatable {
    case missingTitle
    case missingDue
    case conflictingDue
    case missingItem
    case noPendingOccurrence

    public var errorDescription: String? {
        switch self {
        case .missingTitle: "Нужно название напоминания."
        case .missingDue: "Нужна дата и время напоминания."
        case .conflictingDue: "Укажи либо дату со временем, либо дату без времени, но не оба варианта."
        case .missingItem: "Не указано, какое напоминание изменить."
        case .noPendingOccurrence: "Нет ожидающего уведомления, которое можно отложить."
        }
    }
}

/// Shared reminder operations. Authorization stays in Runner/R1; this type
/// only validates calendar semantics and mutates the durable reminder store.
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

    public func list(limit: Int = 20) async throws -> ReminderListResult {
        let timestamp = now()
        let snapshot = try await store.load()
        let active = snapshot.items.filter {
            $0.status == .active && $0.dueAt > timestamp
        }.sorted { $0.dueAt < $1.dueAt }
        let bounded = min(50, max(1, limit))
        let message = active.isEmpty
            ? "Ближайших напоминаний нет."
            : "Ближайшие напоминания: \(min(active.count, bounded)) из \(active.count)."
        return ReminderListResult(items: Array(active.prefix(bounded)), total: active.count, message: message)
    }

    public func create(_ draft: ReminderDraft, operationID: String? = nil,
                       fingerprint: String = "") async throws -> ReminderMutationResult {
        guard let title = draft.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            throw ReminderServiceError.missingTitle
        }
        let timestamp = now()
        let zone = try ReminderDate.timeZone(draft.timeZone, fallback: fallbackTimeZone())
        let due = try resolveDue(draft, timeZone: zone, now: timestamp, current: nil)
        let item = ReminderItem(title: title, dueAt: due.dueAt, isAllDay: due.isAllDay,
                                allDayDate: due.allDayDate, timeZoneID: zone.identifier,
                                createdAt: timestamp)
        let plans = ReminderPlanner.plan(dueAt: due.dueAt, isAllDay: due.isAllDay,
                                         timeZone: zone, now: timestamp)
        let occurrences = plans.map {
            ReminderOccurrence(itemID: item.id, itemRevision: item.revision,
                               kind: $0.kind, fireAt: $0.fireAt, createdAt: timestamp)
        }
        let created = try await store.create(item: item, occurrences: occurrences,
                                             operationID: operationID, fingerprint: fingerprint)
        let urgency = ReminderPlanner.urgency(dueAt: due.dueAt, isAllDay: due.isAllDay, now: timestamp)
        return ReminderMutationResult(item: created, occurrences: occurrences, urgency: urgency)
    }

    public func update(itemID: UUID, revision: Int?, _ draft: ReminderDraft,
                       operationID: String? = nil, fingerprint: String = "") async throws -> ReminderMutationResult {
        let snapshot = try await store.load()
        guard let current = snapshot.item(id: itemID) else { throw ReminderServiceError.missingItem }
        guard current.status == .active else { throw ReminderStoreError.invalidState }
        if let revision, revision != current.revision { throw ReminderStoreError.conflict }
        let timestamp = now()
        let zone = try ReminderDate.timeZone(draft.timeZone ?? current.timeZoneID,
                                             fallback: fallbackTimeZone())
        let title = try resolvedTitle(draft, current: current)
        let due = try resolveDue(draft, timeZone: zone, now: timestamp, current: current)
        let replacement = ReminderItem(id: current.id, title: title, status: .active,
                                       dueAt: due.dueAt, isAllDay: due.isAllDay,
                                       allDayDate: due.allDayDate, timeZoneID: zone.identifier,
                                       createdAt: current.createdAt, updatedAt: timestamp,
                                       revision: current.revision + 1)
        let plans = ReminderPlanner.plan(dueAt: due.dueAt, isAllDay: due.isAllDay,
                                         timeZone: zone, now: timestamp)
        let occurrences = plans.map {
            ReminderOccurrence(itemID: current.id, itemRevision: replacement.revision,
                               kind: $0.kind, fireAt: $0.fireAt, createdAt: timestamp)
        }
        let updated = try await store.update(itemID: current.id, expectedRevision: revision,
                                             replacement: replacement, occurrences: occurrences,
                                             operationID: operationID, fingerprint: fingerprint)
        let urgency = ReminderPlanner.urgency(dueAt: due.dueAt, isAllDay: due.isAllDay, now: timestamp)
        return ReminderMutationResult(item: updated, occurrences: occurrences, urgency: urgency)
    }

    public func cancel(itemID: UUID, revision: Int?, operationID: String? = nil,
                       fingerprint: String = "") async throws -> ReminderMutationResult {
        let timestamp = now()
        let snapshot = try await store.load()
        guard let current = snapshot.item(id: itemID) else { throw ReminderServiceError.missingItem }
        let item = try await store.cancel(itemID: itemID, expectedRevision: revision,
                                          operationID: operationID, fingerprint: fingerprint)
        let urgency = ReminderPlanner.urgency(dueAt: current.dueAt, isAllDay: current.isAllDay, now: timestamp)
        return ReminderMutationResult(item: item, occurrences: [], urgency: urgency)
    }

    /// Snoozes the nearest pending occurrence only. The deadline and the rest of
    /// the notification plan do not move.
    public func snooze(itemID: UUID, minutes: Int, operationID: String? = nil,
                       fingerprint: String = "") async throws -> ReminderMutationResult {
        guard (1...10_080).contains(minutes) else { throw ReminderServiceError.noPendingOccurrence }
        let timestamp = now()
        let snapshot = try await store.load()
        guard let item = snapshot.item(id: itemID), item.status == .active else {
            throw ReminderServiceError.missingItem
        }
        guard let occurrence = snapshot.occurrences
            .filter({ $0.itemID == itemID && ($0.delivery == .pending || $0.delivery == .displayed) })
            .sorted(by: { $0.fireAt < $1.fireAt })
            .first else {
            throw ReminderServiceError.noPendingOccurrence
        }
        let fireAt = timestamp.addingTimeInterval(TimeInterval(minutes * 60))
        let snoozed = try await store.snooze(occurrenceID: occurrence.id, fireAt: fireAt,
                                             operationID: operationID, fingerprint: fingerprint)
        let urgency = ReminderPlanner.urgency(dueAt: item.dueAt, isAllDay: item.isAllDay, now: timestamp)
        return ReminderMutationResult(item: item, occurrences: [snoozed], urgency: urgency)
    }

    public func target(itemID: UUID) async throws -> ReminderTarget? {
        let snapshot = try await store.load()
        return snapshot.item(id: itemID).map(ReminderTarget.init(item:))
    }

    public func item(itemID: UUID) async throws -> ReminderItem? {
        let snapshot = try await store.load()
        return snapshot.item(id: itemID)
    }

    public func reconcile(at timestamp: Date = Date()) async throws -> ReminderReconcileOutcome {
        try await store.reconcile(now: timestamp)
    }

    public func nextWake(after timestamp: Date) async throws -> Date? {
        try await store.reconcile(now: timestamp).next
    }

    @discardableResult
    public func markDisplayed(occurrenceID: UUID) async throws -> ReminderOccurrence {
        try await store.markDelivery(occurrenceID: occurrenceID, delivery: .displayed)
    }

    @discardableResult
    public func markAcknowledged(occurrenceID: UUID) async throws -> ReminderOccurrence {
        try await store.markDelivery(occurrenceID: occurrenceID, delivery: .acknowledged)
    }

    private struct ResolvedDue {
        let dueAt: Date
        let isAllDay: Bool
        let allDayDate: String?
    }

    private func resolveDue(_ draft: ReminderDraft, timeZone: TimeZone,
                            now timestamp: Date, current: ReminderItem?) throws -> ResolvedDue {
        let hasTimed = draft.dueAt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let hasAllDay = draft.dueDate?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        if hasTimed && hasAllDay { throw ReminderServiceError.conflictingDue }
        if !hasTimed && !hasAllDay {
            guard let current else { throw ReminderServiceError.missingDue }
            guard current.dueAt > timestamp else { throw ReminderDateError.pastDue }
            return ResolvedDue(dueAt: current.dueAt, isAllDay: current.isAllDay,
                               allDayDate: current.allDayDate)
        }
        if let dueAt = draft.dueAt, hasTimed {
            let due = try ReminderDate.timed(dueAt, timeZone: timeZone, now: timestamp)
            guard due > timestamp else { throw ReminderDateError.pastDue }
            return ResolvedDue(dueAt: due, isAllDay: false, allDayDate: nil)
        }
        guard let dueDate = draft.dueDate, hasAllDay else { throw ReminderServiceError.missingDue }
        guard ReminderDate.validDay(dueDate) else { throw ReminderDateError.invalidDate(dueDate) }
        let end = try ReminderDate.endOfDay(dueDate, timeZone: timeZone)
        let due = end.addingTimeInterval(-60)
        guard due > timestamp else { throw ReminderDateError.pastDue }
        return ResolvedDue(dueAt: due, isAllDay: true, allDayDate: dueDate)
    }

    private func resolvedTitle(_ draft: ReminderDraft, current: ReminderItem) throws -> String {
        let raw = draft.title ?? current.title
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw ReminderServiceError.missingTitle }
        return title
    }
}
