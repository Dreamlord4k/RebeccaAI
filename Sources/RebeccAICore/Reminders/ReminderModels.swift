import Foundation

public enum ReminderStatus: String, Codable, Sendable, CaseIterable {
    case active, cancelled
}

public enum ReminderOccurrenceKind: String, Codable, Sendable, CaseIterable {
    /// Early notice before the deadline. No completion action.
    case early
    /// The deadline itself. Still no completion action in D1 reminders.
    case due
}

public enum ReminderDelivery: String, Codable, Sendable, CaseIterable {
    case pending, displayed, acknowledged, cancelled
}

public struct ReminderItem: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var status: ReminderStatus
    public var dueAt: Date
    public var isAllDay: Bool
    public var allDayDate: String?
    public var timeZoneID: String
    public var createdAt: Date
    public var updatedAt: Date
    public var revision: Int
    public var cancelledAt: Date?

    public init(id: UUID = UUID(), title: String, status: ReminderStatus = .active,
                dueAt: Date, isAllDay: Bool = false, allDayDate: String? = nil,
                timeZoneID: String, createdAt: Date, updatedAt: Date? = nil,
                revision: Int = 1, cancelledAt: Date? = nil) {
        self.id = id
        self.title = title
        self.status = status
        self.dueAt = dueAt
        self.isAllDay = isAllDay
        self.allDayDate = allDayDate
        self.timeZoneID = timeZoneID
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.revision = revision
        self.cancelledAt = cancelledAt
    }
}

public struct ReminderOccurrence: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var itemID: UUID
    public var itemRevision: Int
    public var kind: ReminderOccurrenceKind
    public var fireAt: Date
    public var delivery: ReminderDelivery
    public var createdAt: Date
    public var updatedAt: Date
    public var displayedAt: Date?
    public var snoozedAt: Date?

    public init(id: UUID = UUID(), itemID: UUID, itemRevision: Int,
                kind: ReminderOccurrenceKind, fireAt: Date,
                delivery: ReminderDelivery = .pending, createdAt: Date,
                updatedAt: Date? = nil, displayedAt: Date? = nil, snoozedAt: Date? = nil) {
        self.id = id
        self.itemID = itemID
        self.itemRevision = itemRevision
        self.kind = kind
        self.fireAt = fireAt
        self.delivery = delivery
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.displayedAt = displayedAt
        self.snoozedAt = snoozedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, itemID, itemRevision, kind, fireAt, delivery, createdAt, updatedAt, displayedAt, snoozedAt
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        itemID = try values.decode(UUID.self, forKey: .itemID)
        itemRevision = try values.decode(Int.self, forKey: .itemRevision)
        kind = try values.decodeIfPresent(ReminderOccurrenceKind.self, forKey: .kind) ?? .due
        fireAt = try values.decode(Date.self, forKey: .fireAt)
        delivery = try values.decode(ReminderDelivery.self, forKey: .delivery)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        displayedAt = try values.decodeIfPresent(Date.self, forKey: .displayedAt)
        snoozedAt = try values.decodeIfPresent(Date.self, forKey: .snoozedAt)
    }
}

public struct ReminderOperation: Codable, Equatable, Sendable {
    public var operationID: String
    public var fingerprint: String
    public var action: String
    public var itemID: UUID
    public var itemRevision: Int
    public var occurrenceID: UUID?
    public var createdAt: Date

    public init(operationID: String, fingerprint: String, action: String, itemID: UUID,
                itemRevision: Int, occurrenceID: UUID? = nil, createdAt: Date) {
        self.operationID = operationID
        self.fingerprint = fingerprint
        self.action = action
        self.itemID = itemID
        self.itemRevision = itemRevision
        self.occurrenceID = occurrenceID
        self.createdAt = createdAt
    }
}

public struct ReminderSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public var schemaVersion: Int
    public var revision: Int
    public var items: [ReminderItem]
    public var occurrences: [ReminderOccurrence]
    public var operations: [ReminderOperation]

    public init(schemaVersion: Int = Self.currentVersion, revision: Int = 0,
                items: [ReminderItem] = [], occurrences: [ReminderOccurrence] = [],
                operations: [ReminderOperation] = []) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.items = items
        self.occurrences = occurrences
        self.operations = operations
    }

    public func item(id: UUID) -> ReminderItem? { items.first { $0.id == id } }
    public func occurrence(id: UUID) -> ReminderOccurrence? { occurrences.first { $0.id == id } }
}

public struct ReminderReconcileOutcome: Sendable {
    public let pending: [ReminderOccurrence]
    public let next: Date?

    public init(pending: [ReminderOccurrence], next: Date?) {
        self.pending = pending
        self.next = next
    }
}

public enum ReminderStoreError: Error, LocalizedError, Equatable {
    case corrupt
    case unsupportedVersion(Int)
    case limitExceeded
    case notFound
    case conflict
    case operationConflict
    case invalidState
    case lockFailed
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .corrupt: "Файл напоминаний повреждён; он не изменён."
        case .unsupportedVersion(let version): "Неподдерживаемая версия напоминаний: \(version)."
        case .limitExceeded: "Достигнут предел напоминаний."
        case .notFound: "Напоминание не найдено."
        case .conflict: "Напоминание уже изменено; обнови список и повтори."
        case .operationConflict: "Повтор операции с другим содержимым отклонён."
        case .invalidState: "Действие недоступно в текущем состоянии напоминания."
        case .lockFailed: "Не удалось получить доступ к файлу напоминаний."
        case .unavailable(let reason): "Напоминания недоступны: \(reason)"
        }
    }
}
