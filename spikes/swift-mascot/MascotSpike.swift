import AppKit

private let mascotSize = NSSize(width: 160, height: 200)

final class MascotView: NSView {
    var onClick: (() -> Void)?
    var onRelease: (() -> Void)?
    var onPointerMove: (() -> Void)?
    private var pressedAt: NSPoint?
    private var windowOrigin: NSPoint = .zero
    private var moved = false
    private var menuVisible = false

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func silhouette() -> NSBezierPath {
        let path = NSBezierPath()
        path.appendOval(in: NSRect(x: 47, y: 123, width: 66, height: 69))
        path.appendRoundedRect(NSRect(x: 50, y: 57, width: 60, height: 78), xRadius: 18, yRadius: 18)
        path.appendRoundedRect(NSRect(x: 33, y: 52, width: 23, height: 69), xRadius: 9, yRadius: 9)
        path.appendRoundedRect(NSRect(x: 104, y: 52, width: 23, height: 69), xRadius: 9, yRadius: 9)
        path.appendRoundedRect(NSRect(x: 54, y: 8, width: 23, height: 59), xRadius: 8, yRadius: 8)
        path.appendRoundedRect(NSRect(x: 83, y: 8, width: 23, height: 59), xRadius: 8, yRadius: 8)
        return path
    }

    func containsMascot(_ point: NSPoint) -> Bool {
        bounds.contains(point) && silhouette().contains(point)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return containsMascot(local) ? self : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = silhouette()
        NSColor(calibratedRed: 0.07, green: 0.20, blue: 0.26, alpha: 0.95).setFill()
        path.fill()
        NSColor(calibratedRed: 0.34, green: 0.91, blue: 0.94, alpha: 1).setStroke()
        path.lineWidth = 2
        path.stroke()

        NSColor(calibratedRed: 0.98, green: 0.50, blue: 0.76, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 66, y: 154, width: 7, height: 5)).fill()
        NSBezierPath(ovalIn: NSRect(x: 88, y: 154, width: 7, height: 5)).fill()

        if menuVisible {
            let badge = NSBezierPath(roundedRect: NSRect(x: 105, y: 4, width: 53, height: 22),
                                     xRadius: 6, yRadius: 6)
            NSColor(calibratedRed: 0.07, green: 0.20, blue: 0.26, alpha: 0.96).setFill()
            badge.fill()
            NSColor.systemTeal.setStroke()
            badge.stroke()
            ("Меню" as NSString).draw(
                in: NSRect(x: 113, y: 7, width: 45, height: 16),
                withAttributes: [.foregroundColor: NSColor.white,
                                 .font: NSFont.systemFont(ofSize: 12)]
            )
        }
    }

    override func mouseMoved(with event: NSEvent) {
        onPointerMove?()
    }

    override func mouseDown(with event: NSEvent) {
        pressedAt = NSEvent.mouseLocation
        windowOrigin = window?.frame.origin ?? .zero
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressedAt, let window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - start.x
        let dy = current.y - start.y
        if !moved && hypot(dx, dy) < 6 { return }
        moved = true
        window.setFrameOrigin(NSPoint(x: windowOrigin.x + dx, y: windowOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        guard pressedAt != nil else { return }
        pressedAt = nil
        if moved {
            onRelease?()
        } else {
            menuVisible.toggle()
            needsDisplay = true
            onClick?()
        }
        onPointerMove?()
    }
}

final class MascotController: NSObject, NSApplicationDelegate {
    private var window: NSPanel?
    private var view: MascotView?
    private var localMonitor: Any?
    private var globalMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = NSPoint(x: area.maxX - mascotSize.width - 16, y: area.minY + 16)
        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: mascotSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "RebeccAI Swift Spike"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces]

        let mascot = MascotView(frame: NSRect(origin: .zero, size: mascotSize))
        mascot.onClick = { print("Mascot click") }
        mascot.onRelease = { [weak self] in self?.clampToScreen() }
        mascot.onPointerMove = { [weak self] in self?.updateClickThrough() }
        panel.contentView = mascot
        window = panel
        view = mascot

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.updateClickThrough()
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.updateClickThrough()
        }
        updateClickThrough()
        panel.orderFrontRegardless()
        print("Swift mascot spike ready")
    }

    private func updateClickThrough() {
        guard let window, let view else { return }
        let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let viewPoint = view.convert(windowPoint, from: nil)
        let shouldIgnore = !view.containsMascot(viewPoint)
        if window.ignoresMouseEvents != shouldIgnore {
            window.ignoresMouseEvents = shouldIgnore
        }
    }

    private func clampToScreen() {
        guard let window else { return }
        let area = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        let x = min(max(window.frame.minX, area.minX), area.maxX - window.frame.width)
        let y = min(max(window.frame.minY, area.minY), area.maxY - window.frame.height)
        window.setFrameOrigin(NSPoint(x: x, y: y))
        print("Mascot drag ended at \(Int(x)), \(Int(y))")
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
    }
}

@main
struct MascotSpike {
    static func main() {
        let application = NSApplication.shared
        let controller = MascotController()
        application.delegate = controller
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
