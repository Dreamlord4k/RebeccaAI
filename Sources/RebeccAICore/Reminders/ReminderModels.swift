import Foundation

public enum ReminderKind: String, Codable, Sendable, CaseIterable {
    case task, event
}

public enum ReminderStatus: String, Codable, Sendable, CaseIterable {
    case active, overdue, completed, cancelled

    public var isArchive: Bool { self != .active }
}

public enum ReminderDelivery: String, Codable, Sendable, CaseIterable {
    case pending, displayed, acknowledged, cancelled
}

public struct ReminderItem: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var kind: ReminderKind
    public var status: ReminderStatus
    public var dueAt: Date
    public var isAllDay: Bool
    public var allDayDate: String?
    public var timeZoneID: String
    public var createdAt: Date
    public var updatedAt: Date
    public var revision: Int
    public var completedAt: Date?
    public var cancelledAt: Date?

    public init(id: UUID = UUID(), title: String, kind: ReminderKind = .task,
                status: ReminderStatus = .active, dueAt: Date, isAllDay: Bool = false,
                allDayDate: String? = nil, timeZoneID: String,
                createdAt: Date, updatedAt: Date? = nil, revision: Int = 1,
                completedAt: Date? = nil, cancelledAt: Date? = nil) {
        self.id = id
        self.title = title
        self.kind = kind
        self.status = status
        self.dueAt = dueAt
        self.isAllDay = isAllDay
        self.allDayDate = allDayDate
        self.timeZoneID = timeZoneID
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.revision = revision
        self.completedAt = completedAt
        self.cancelledAt = cancelledAt
    }
}

public struct ReminderOccurrence: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var itemID: UUID
    public var itemRevision: Int
    public var fireAt: Date
    public var delivery: ReminderDelivery
    public var createdAt: Date
    public var updatedAt: Date
    public var displayedAt: Date?
    public var snoozedAt: Date?

    public init(id: UUID = UUID(), itemID: UUID, itemRevision: Int, fireAt: Date,
                delivery: ReminderDelivery = .pending, createdAt: Date, updatedAt: Date? = nil,
                displayedAt: Date? = nil, snoozedAt: Date? = nil) {
        self.id = id
        self.itemID = itemID
        self.itemRevision = itemRevision
        self.fireAt = fireAt
        self.delivery = delivery
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.displayedAt = displayedAt
        self.snoozedAt = snoozedAt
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
    public let overdue: [ReminderItem]
    public let changed: Bool

    public init(pending: [ReminderOccurrence], overdue: [ReminderItem], changed: Bool) {
        self.pending = pending
        self.overdue = overdue
        self.changed = changed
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
