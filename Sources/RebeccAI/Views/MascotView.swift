import AppKit
import RebeccAICore

final class MascotView: NSView {
    var onPress: (() -> Void)?
    var onRelease: ((CGPoint) -> Void)?
    var onPointerMove: (() -> Void)?

    private var pressedAt: NSPoint?
    private var windowOrigin: NSPoint = .zero
    private var moved = false
    private var menuVisible = false
    private var lastDragSample: (point: NSPoint, time: TimeInterval)?
    private var releaseVelocity: CGPoint = .zero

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
        onPress?()
        pressedAt = NSEvent.mouseLocation
        windowOrigin = window?.frame.origin ?? .zero
        moved = false
        lastDragSample = (NSEvent.mouseLocation, event.timestamp)
        releaseVelocity = .zero
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressedAt, let window else { return }
        let current = NSEvent.mouseLocation
        if !moved && !MascotDrag.hasStarted(from: start, to: current) { return }
        moved = true
        if let previous = lastDragSample {
            let elapsed = event.timestamp - previous.time
            if elapsed > 0.005 && elapsed < 0.08 {
                releaseVelocity = CGPoint(
                    x: (current.x - previous.point.x) / elapsed,
                    y: (current.y - previous.point.y) / elapsed
                )
            } else {
                releaseVelocity = .zero
            }
        }
        lastDragSample = (current, event.timestamp)
        window.setFrameOrigin(NSPoint(
            x: windowOrigin.x + current.x - start.x,
            y: windowOrigin.y + current.y - start.y
        ))
    }

    override func mouseUp(with event: NSEvent) {
        guard pressedAt != nil else { return }
        pressedAt = nil
        if moved {
            let recent = lastDragSample.map { event.timestamp - $0.time <= 0.08 } ?? false
            onRelease?(recent ? releaseVelocity : .zero)
        } else {
            menuVisible.toggle()
            needsDisplay = true
        }
        lastDragSample = nil
        onPointerMove?()
    }
}
