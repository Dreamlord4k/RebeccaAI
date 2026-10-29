import AppKit
import RebeccAICore

@MainActor
final class MascotInteraction {
    var onPositionChanged: (() -> Void)?
    private let panel: NSPanel
    private let view: MascotView
    private var localMonitor: Any?
    private var globalMonitor: Any?

    init(panel: NSPanel, view: MascotView) {
        self.panel = panel
        self.view = view
        panel.acceptsMouseMovedEvents = true
        view.onPointerMove = { [weak self] in self?.updateClickThrough() }
        view.onRelease = { [weak self] in
            self?.clampToScreen()
            self?.onPositionChanged?()
        }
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
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }

    private func updateClickThrough() {
        let windowPoint = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        let viewPoint = view.convert(windowPoint, from: nil)
        let shouldIgnore = !view.containsMascot(viewPoint)
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }
    }

    private func clampToScreen() {
        let area = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        panel.setFrameOrigin(MascotPositioning.clamped(panel.frame.origin, in: area, size: panel.frame.size))
    }
}
