import AppKit
import RebeccAICore

/// App lifecycle adapter for the D1 scheduler. It owns OS notifications and the
/// one-shot timer handle; reminder semantics stay in Core.
@MainActor
final class ReminderRuntime {
    private let scheduler: ReminderScheduler
    private var observers: [NSObjectProtocol] = []
    private var started = false

    init(service: ReminderService,
         onWake: @escaping @Sendable (ReminderWake) async -> Void) {
        scheduler = ReminderScheduler(service: service, onWake: onWake)
    }

    func start() {
        guard !started else { return }
        started = true
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handle(.wake) }
        })
        let clockEvents: [(String, ReminderWakeReason)] = [
            ("NSSystemClockDidChangeNotification", .clockChange),
            ("NSSystemTimeZoneDidChangeNotification", .timeZoneChange),
        ]
        for (name, reason) in clockEvents {
            observers.append(NotificationCenter.default.addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.handle(reason) }
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: .reminderStoreChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handle(.manual) }
        })
        Task { await scheduler.start() }
    }

    func stop() {
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        started = false
        let scheduler = self.scheduler
        Task { await scheduler.stop() }
    }

    private func handle(_ reason: ReminderWakeReason) {
        Task { await scheduler.handle(reason) }
    }
}
