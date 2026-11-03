import AppKit
import RebeccAICore

@MainActor
final class MascotInteraction {
    var onPositionChanged: (() -> Void)?
    private let panel: NSPanel
    private let view: MascotView
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var inertiaTimer: Timer?

    init(panel: NSPanel, view: MascotView) {
        self.panel = panel
        self.view = view
        panel.acceptsMouseMovedEvents = true
        view.onPress = { [weak self] in self?.stopInertia() }
        view.onPointerMove = { [weak self] in self?.updateClickThrough() }
        view.onRelease = { [weak self] velocity in self?.startInertia(velocity) }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.updateClickThrough()
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.updateClickThrough()
        }
        updateClickThrough()
    }

    func stop() {
        stopInertia()
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }

    func cancelInertia() { stopInertia() }

    private func updateClickThrough() {
        let windowPoint = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        let viewPoint = view.convert(windowPoint, from: nil)
        let shouldIgnore = !view.containsMascot(viewPoint)
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }
    }

    private func clampToScreen() {
        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? panel.screen ?? NSScreen.main
        let area = screen?.visibleFrame ?? panel.frame
        panel.setFrameOrigin(MascotPositioning.clamped(panel.frame.origin, in: area, size: panel.frame.size))
    }

    private func stopInertia() {
        guard let inertiaTimer else { return }
        inertiaTimer.invalidate()
        self.inertiaTimer = nil
        onPositionChanged?()
    }

    private func startInertia(_ velocity: CGPoint) {
        stopInertia()
        clampToScreen()
        let area = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        let origin = panel.frame.origin
        let target = MascotInertia.target(
            from: origin,
            velocity: velocity,
            in: area,
            size: panel.frame.size,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
        guard target != origin else {
            onPositionChanged?()
            return
        }

        let started = ProcessInfo.processInfo.systemUptime
        let duration = MascotInertia.duration(for: velocity)
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated {
                self.advanceInertia(started: started, duration: duration, origin: origin, target: target, area: area)
            }
        }
        inertiaTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func advanceInertia(
        started: TimeInterval,
        duration: TimeInterval,
        origin: CGPoint,
        target: CGPoint,
        area: CGRect
    ) {
        let progress = min(1, (ProcessInfo.processInfo.systemUptime - started) / duration)
        let eased = 1 - pow(1 - progress, 3)
        let point = CGPoint(
            x: origin.x + (target.x - origin.x) * eased,
            y: origin.y + (target.y - origin.y) * eased
        )
        panel.setFrameOrigin(MascotPositioning.clamped(point, in: area, size: panel.frame.size))
        if progress >= 1 {
            inertiaTimer?.invalidate()
            inertiaTimer = nil
            onPositionChanged?()
        }
    }
}
