import Foundation

public enum ReminderWakeReason: String, Sendable {
    case launch, wake, timer, clockChange, timeZoneChange, manual
}

public struct ReminderWake: Sendable {
    public let reason: ReminderWakeReason
    public let pending: [ReminderOccurrence]
    public let overdue: [ReminderItem]
    public let next: Date?

    public init(reason: ReminderWakeReason, pending: [ReminderOccurrence],
                overdue: [ReminderItem], next: Date?) {
        self.reason = reason
        self.pending = pending
        self.overdue = overdue
        self.next = next
    }
}

public enum ReminderSchedule {
    /// A long sleep is capped so a wall-clock/timezone change or a missed
    /// wake cannot leave the timer asleep for days. Recomputing uses the store,
    /// never a model.
    public static let maxSleepSeconds: TimeInterval = 3_600
    public static let minimumSleepSeconds: TimeInterval = 0.05
    public static let retrySeconds: TimeInterval = 60

    public static func delay(until date: Date, now: Date) -> TimeInterval {
        let raw = date.timeIntervalSince(now)
        guard raw.isFinite else { return minimumSleepSeconds }
        return min(maxSleepSeconds, max(minimumSleepSeconds, raw))
    }
}

/// One-shot D1 timer. The store is the source of truth; this actor only decides
/// when to reconcile and hands due occurrences to the App bubble presenter.
public actor ReminderScheduler {
    private let service: ReminderService
    private let now: @Sendable () -> Date
    private let onWake: @Sendable (ReminderWake) async -> Void
    private var timer: Task<Void, Never>?
    private var started = false

    public init(service: ReminderService,
                now: @escaping @Sendable () -> Date = { Date() },
                onWake: @escaping @Sendable (ReminderWake) async -> Void) {
        self.service = service
        self.now = now
        self.onWake = onWake
    }

    public func start() async {
        guard !started else { return }
        started = true
        await reconcile(reason: .launch)
    }

    public func handle(_ reason: ReminderWakeReason) async {
        guard started else { return }
        await reconcile(reason: reason)
    }

    public func stop() {
        started = false
        timer?.cancel()
        timer = nil
    }

    public func timerFired() async {
        guard started else { return }
        await reconcile(reason: .timer)
    }

    private func reconcile(reason: ReminderWakeReason) async {
        let timestamp = now()
        do {
            let outcome = try await service.reconcile(at: timestamp)
            let next = try await service.nextWake(after: timestamp)
            if !outcome.pending.isEmpty || !outcome.overdue.isEmpty {
                await onWake(ReminderWake(reason: reason, pending: outcome.pending,
                                          overdue: outcome.overdue, next: next))
            }
            schedule(next)
        } catch {
            NSLog("RebeccAI reminders unavailable: %@", error.localizedDescription)
            schedule(timestamp.addingTimeInterval(ReminderSchedule.retrySeconds))
        }
    }

    private func schedule(_ next: Date?) {
        timer?.cancel()
        timer = nil
        guard started, let next else { return }
        let seconds = ReminderSchedule.delay(until: next, now: now())
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.timerFired()
        }
    }
}
