import AppKit
import RebeccAICore

@MainActor
final class MascotMotionController {
    private weak var view: MascotView?
    private var settings = Settings()
    private var timer: Timer?
    private var fullscreenTimer: Timer?
    private(set) var quiet = false
    private(set) var quietStatus = ""
    var onQuietChange: ((Bool) -> Void)?
    var onQuietStatusChange: ((String) -> Void)?
    var onMotion: ((MascotMotionFrame) -> Void)?
    private var stressLevel = 0
    private var onBattery: Bool?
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

    func apply(_ settings: Settings) {
        self.settings = settings
        fullscreenTimer?.invalidate()
        fullscreenTimer = nil
        if settings.quiet.enabled && settings.quiet.fullscreen {
            let timer = Timer(timeInterval: EnergyPolicy.conserving(enabled: settings.energy.enabled, onBattery: onBattery) ? 6 : 3, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkFullscreen() }
            }
            fullscreenTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        refresh()
    }
    func setPower(_ value: Bool?) {
        guard onBattery != value else { return }
        onBattery = value
        apply(settings)
    }
    func setStress(_ level: Int) { stressLevel = max(0, min(4, level)) }

    func stop() {
        timer?.invalidate(); timer = nil
        fullscreenTimer?.invalidate(); fullscreenTimer = nil
        activity.stop()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
    }

    private func fullscreenState() -> FullscreenState {
        settings.quiet.enabled && settings.quiet.fullscreen ? FullscreenAccess.current() : .unknown
    }

    private func currentQuiet() -> Bool {
        BehaviorPolicy.isQuiet(settings: settings.quiet, active: activity.current, fullscreen: fullscreenState())
    }

    private func checkFullscreen() {
        if currentQuiet() != quiet { refresh() }
    }

    private func refresh() {
        timer?.invalidate(); timer = nil
        let workspace = NSWorkspace.shared
        let wasQuiet = quiet
        let state = fullscreenState()
        let reason = BehaviorPolicy.quietReason(settings: settings.quiet, active: activity.current, fullscreen: state)
        quiet = reason != nil
        if quiet != wasQuiet { onQuietChange?(quiet) }
        let status: String
        if let reason {
            status = "Тихий режим: \(reason.description)"
        } else if settings.quiet.enabled && settings.quiet.fullscreen && !FullscreenAccess.isTrusted {
            status = "Проверка fullscreen недоступна: нет доступа AX"
        } else {
            status = ""
        }
        if status != quietStatus {
            quietStatus = status
            onQuietStatusChange?(status)
        }
        let reduced = workspace.accessibilityDisplayShouldReduceMotion
        let initial = MascotMotion.frame(liveliness: settings.liveliness, quiet: quiet, reduceMotion: reduced, time: 0)
        view?.setMotion(initial)
        onMotion?(initial)
        guard !quiet, !reduced, settings.liveliness > 0 else { return }
        guard let motionInterval = EnergyPolicy.animationInterval(liveliness: settings.liveliness, enabled: settings.energy.enabled, onBattery: onBattery) else { return }
        let interval = min(motionInterval, view?.desiredFrameInterval ?? motionInterval)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let frame = MascotMotion.frame(liveliness: self.settings.liveliness, quiet: false,
                                              reduceMotion: false, time: ProcessInfo.processInfo.systemUptime, stress: self.stressLevel)
                self.view?.setMotion(frame)
                self.onMotion?(frame)
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}
