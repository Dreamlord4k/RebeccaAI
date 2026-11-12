import Foundation

public enum BubbleKind: String, Codable, Sendable, CaseIterable {
    case error, activeOperation, requestedResult, translation, reminder, fact, idle

    public var priority: Int {
        switch self {
        case .error: 100
        case .activeOperation: 90
        case .requestedResult: 80
        case .translation: 70
        case .reminder: 60
        case .fact: 20
        case .idle: 10
        }
    }
}

public enum BubbleAction: String, Codable, Sendable, CaseIterable {
    case done, snooze, dismiss, openChat, acknowledge
}

public struct BubbleEvent: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: BubbleKind
    public let title: String
    public let text: String
    public let detail: String
    public let busy: Bool
    public let canOpen: Bool
    public let actions: Set<BubbleAction>
    public let groupKey: String?
    public let contextID: String?
    public let revision: Int?
    public let priority: Int
    public let createdAt: Date
    public let autoDismissSeconds: Double?

    public init(id: String, kind: BubbleKind, title: String = "", text: String,
                detail: String = "", busy: Bool = false, canOpen: Bool = true,
                actions: Set<BubbleAction> = [], groupKey: String? = nil,
                contextID: String? = nil, revision: Int? = nil, priority: Int? = nil,
                createdAt: Date = Date(), autoDismissSeconds: Double? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.text = text
        self.detail = detail
        self.busy = busy
        self.canOpen = canOpen
        self.actions = actions
        self.groupKey = groupKey
        self.contextID = contextID
        self.revision = revision
        self.priority = priority ?? kind.priority
        self.createdAt = createdAt
        self.autoDismissSeconds = autoDismissSeconds
    }
}

/// One shared bubble queue for D1, S7, idle and later F1. It never grants
/// permissions and never calls a service; the presenter decides what to show.
public struct BubbleQueue: Sendable {
    public static let maxEvents = 100
    public private(set) var events: [BubbleEvent] = []
    private var pausedKinds: Set<BubbleKind> = []

    public init() {}

    public mutating func enqueue(_ event: BubbleEvent) {
        if let index = events.firstIndex(where: { $0.id == event.id }) {
            let old = events[index]
            events[index] = BubbleEvent(
                id: old.id, kind: event.kind, title: event.title, text: event.text,
                detail: event.detail, busy: event.busy, canOpen: event.canOpen,
                actions: event.actions, groupKey: event.groupKey,
                contextID: event.contextID, revision: event.revision, priority: event.priority,
                createdAt: old.createdAt, autoDismissSeconds: event.autoDismissSeconds
            )
        } else {
            if events.count >= Self.maxEvents {
                if let index = events.firstIndex(where: { $0.kind == .idle || $0.kind == .fact }) {
                    events.remove(at: index)
                } else {
                    events.removeFirst()
                }
            }
            events.append(event)
        }
    }

    public mutating func acknowledge(_ id: String) {
        events.removeAll { $0.id == id }
    }

    public mutating func removeAll(kinds: Set<BubbleKind>) {
        events.removeAll { kinds.contains($0.kind) }
    }

    public mutating func pause(_ kinds: Set<BubbleKind>) {
        pausedKinds.formUnion(kinds)
    }

    public mutating func resume(_ kinds: Set<BubbleKind>) {
        pausedKinds.subtract(kinds)
    }

    public func paused(_ kind: BubbleKind) -> Bool { pausedKinds.contains(kind) }

    public func event(id: String) -> BubbleEvent? { events.first { $0.id == id } }

    public func best() -> BubbleEvent? {
        events.filter { !pausedKinds.contains($0.kind) }.max { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority < rhs.priority
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    public var pending: [BubbleEvent] {
        events.filter { !pausedKinds.contains($0.kind) }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                return lhs.createdAt < rhs.createdAt
            }
    }

    public var reminderCount: Int { events.filter { $0.kind == .reminder }.count }
    public var pendingCount: Int { pending.count }
    public var allCount: Int { events.count }
}
