import AppKit

final class MascotPlaceholderView: NSView {
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let silhouette = NSBezierPath()
        silhouette.appendOval(in: NSRect(x: 47, y: 123, width: 66, height: 69))
        silhouette.appendRoundedRect(NSRect(x: 50, y: 57, width: 60, height: 78), xRadius: 18, yRadius: 18)
        silhouette.appendRoundedRect(NSRect(x: 33, y: 52, width: 23, height: 69), xRadius: 9, yRadius: 9)
        silhouette.appendRoundedRect(NSRect(x: 104, y: 52, width: 23, height: 69), xRadius: 9, yRadius: 9)
        silhouette.appendRoundedRect(NSRect(x: 54, y: 8, width: 23, height: 59), xRadius: 8, yRadius: 8)
        silhouette.appendRoundedRect(NSRect(x: 83, y: 8, width: 23, height: 59), xRadius: 8, yRadius: 8)
        NSColor(calibratedRed: 0.07, green: 0.20, blue: 0.26, alpha: 0.95).setFill()
        silhouette.fill()
        NSColor(calibratedRed: 0.34, green: 0.91, blue: 0.94, alpha: 1).setStroke()
        silhouette.lineWidth = 2
        silhouette.stroke()
        NSColor(calibratedRed: 0.98, green: 0.50, blue: 0.76, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 66, y: 154, width: 7, height: 5)).fill()
        NSBezierPath(ovalIn: NSRect(x: 88, y: 154, width: 7, height: 5)).fill()
    }
}
