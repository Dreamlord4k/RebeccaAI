import Foundation

/// Opt-in local chat retention. `forever` is the default and means no cleanup.
/// The app never deletes user files outside its own conversation store.
public enum RetentionPeriod: String, Codable, CaseIterable, Hashable, Sendable {
    case forever
    case year
    case ninetyDays
    case thirtyDays
    case sevenDays

    public var title: String {
        switch self {
        case .forever: "Всегда"
        case .year: "1 год"
        case .ninetyDays: "90 дней"
        case .thirtyDays: "30 дней"
        case .sevenDays: "7 дней"
        }
    }

    /// Days used by cleanup. A calendar year is represented as 365 days for
    /// deterministic boundary tests; this is not a calendar-date calculation.
    public var days: Int? {
        switch self {
        case .forever: nil
        case .year: 365
        case .ninetyDays: 90
        case .thirtyDays: 30
        case .sevenDays: 7
        }
    }

    public var interval: TimeInterval? {
        days.map { Double($0) * 24 * 60 * 60 }
    }

    /// Boundary is inclusive: a chat exactly at the retention interval is old.
    public func isExpired(lastActivity: Date, now: Date) -> Bool {
        guard let interval else { return false }
        return now.timeIntervalSince(lastActivity) >= interval
    }
}
