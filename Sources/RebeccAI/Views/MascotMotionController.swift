import AppKit
import RebeccAICore

@MainActor
final class MascotMotionController {
    private weak var view: MascotView?
    private var settings = Settings()
    private var timer: Timer?
    private var stressLevel = 0
    private var observers: [NSObjectProtocol] = []
    private let activity = ActivityMonitor()

    init(view: MascotView) {
        self.view = view
        let center = NSWorkspace.shared.notificationCenter
        activity.onChange = { [weak self] in self?.refresh() }
        observers.append(center.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
    }

    func apply(_ settings: Settings) { self.settings = settings; refresh() }
    func setStress(_ level: Int) { stressLevel = max(0, min(4, level)) }

    func stop() {
        timer?.invalidate(); timer = nil
        activity.stop()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
    }

    private func refresh() {
        timer?.invalidate(); timer = nil
        let workspace = NSWorkspace.shared
        let quiet = activity.current.isQuiet(in: settings.quiet)
        let reduced = workspace.accessibilityDisplayShouldReduceMotion
        view?.setMotion(MascotMotion.frame(liveliness: settings.liveliness, quiet: quiet, reduceMotion: reduced, time: 0))
        guard !quiet, !reduced, settings.liveliness > 0 else { return }
        let timer = Timer(timeInterval: 1.0 / Double(settings.liveliness * 2), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.view?.setMotion(MascotMotion.frame(liveliness: self.settings.liveliness, quiet: false,
                                                         reduceMotion: false, time: ProcessInfo.processInfo.systemUptime, stress: self.stressLevel))
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}
