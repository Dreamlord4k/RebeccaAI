import AppKit
import RebeccAICore

@MainActor
final class TaskRuntime {
    private let scheduler: TaskNoticeScheduler
    private var observers: [NSObjectProtocol] = []
    private var started = false

    init(service: TaskService,
         obsidian: @escaping @Sendable () -> ObsidianSettings?,
         hours: @escaping @Sendable () -> (morning: Int, review: Int),
         stateFile: URL,
         onNotice: @escaping @Sendable (TaskNotice) async -> Bool) {
        scheduler = TaskNoticeScheduler(
            service: service,
            obsidian: obsidian,
            stateStore: TaskNoticeStateStore(file: stateFile),
            hours: hours,
            onNotice: onNotice
        )
    }

    func start() {
        guard !started else { return }
        started = true
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handle() }
        })
        for name in ["NSSystemClockDidChangeNotification", "NSSystemTimeZoneDidChangeNotification"] {
            observers.append(NotificationCenter.default.addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.handle() }
            })
        }
        Task { await scheduler.start() }
    }

    func refresh() {
        handle()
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

    private func handle() {
        Task { await scheduler.handle() }
    }
}
