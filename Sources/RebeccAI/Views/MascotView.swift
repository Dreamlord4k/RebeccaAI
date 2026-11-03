import AppKit
import RebeccAICore

final class MascotView: NSView {
    var onPress: (() -> Void)?
    var onClick: (() -> Void)?
    var onDragStart: (() -> Void)?
    var onRelease: ((CGPoint) -> Void)?
    var onPointerMove: (() -> Void)?

    private var sprites: [CharacterPose: MascotSpriteSet] = [:]
    private var styledSprites: [String: NSImage] = [:]
    private var pose: CharacterPose = .idle
    private var stressLevel = 0
    private var dangerColor = NSColor.clear
    private var motion = MascotMotion.frame(liveliness: 0, quiet: false, reduceMotion: false, time: 0)
    private var glowColor = NSColor.clear

    func setMotion(_ frame: MascotMotionFrame) {
        motion = frame
        needsDisplay = true
    }

    private var animatedBounds: NSRect {
        bounds.insetBy(dx: 2, dy: 3).offsetBy(dx: motion.glitchOffset, dy: motion.verticalOffset)
    }


    func setPack(_ pack: CharacterPack?) {
        sprites = [:]
        styledSprites = [:]
        if let pack {
            let danger = String(pack.manifest.palette.danger.dropFirst())
            if let rgb = UInt32(danger, radix: 16) {
                dangerColor = NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                                      green: CGFloat((rgb >> 8) & 255) / 255,
                                      blue: CGFloat(rgb & 255) / 255, alpha: 1)
            }
            let hex = String(pack.manifest.palette.primary.dropFirst())
            if let rgb = UInt32(hex, radix: 16) {
                glowColor = NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                                    green: CGFloat((rgb >> 8) & 255) / 255,
                                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
            }
            for pose in CharacterPose.allCases { sprites[pose] = MascotSpriteSet(pack: pack, pose: pose) }
            if let first = sprites.values.first, sprites.values.allSatisfy({ $0.width == first.width && $0.height == first.height }) {
                let union = sprites.values.reduce(CGRect.null) { $0.union($1.visibleBounds) }
                if !union.isNull {
                    let frame = CGRect(x: 0, y: 0, width: first.width, height: first.height)
                    let padded = union.insetBy(dx: -8, dy: -8).intersection(frame).integral
                    for (pose, sprite) in sprites { sprites[pose] = sprite.cropped(to: padded) ?? sprite }
                }
            }
        }
        needsDisplay = true
        onPointerMove?()
    }

    func setPose(_ pose: CharacterPose) {
        self.pose = pose
        needsDisplay = true
        onPointerMove?()
    }

    func setStress(_ level: Int) {
        let value = max(0, min(4, level))
        guard value != stressLevel else { return }
        stressLevel = value
        needsDisplay = true
        onPointerMove?()
    }

    private var currentSpriteSet: MascotSpriteSet? {
        let displayed = pose == .idle && stressLevel >= 3 ? CharacterPose.breakdown : pose
        return sprites[displayed] ?? sprites[.idle]
    }

    var desiredFrameInterval: TimeInterval? {
        sprites.values.compactMap { set in
            set.frames.count > 1 ? 1 / Double(set.fps) : nil
        }.min()
    }

    private func currentSprite(at time: TimeInterval) -> (index: Int, sprite: MascotSprite)? {
        currentSpriteSet?.frame(at: time)
    }

    private var pressedAt: NSPoint?
    private var windowOrigin: NSPoint = .zero
    private var moved = false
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
        guard bounds.contains(point) else { return false }
        if let current = currentSprite(at: ProcessInfo.processInfo.systemUptime) {
            return current.sprite.contains(point, in: animatedBounds)
        }
        return silhouette().contains(point)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return containsMascot(local) ? self : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        if let current = currentSprite(at: ProcessInfo.processInfo.systemUptime) {
            let sprite = current.sprite
            NSGraphicsContext.current?.imageInterpolation = .none
            NSGraphicsContext.saveGraphicsState()
            if motion.glowOpacity > 0 {
                let shadow = NSShadow()
                shadow.shadowColor = glowColor.withAlphaComponent(motion.glowOpacity)
                shadow.shadowBlurRadius = 5
                shadow.shadowOffset = .zero
                shadow.set()
            }
            let rect = sprite.destination(in: animatedBounds)
            let displayed = pose == .idle && stressLevel >= 3 ? CharacterPose.breakdown : pose
            let key = "\(displayed.rawValue):\(stressLevel):\(current.index)"
            if styledSprites[key] == nil {
                styledSprites[key] = sprite.styled(glow: glowColor, danger: dangerColor, stress: stressLevel)
            }
            (styledSprites[key] ?? sprite.image).draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            return
        }
        // Neutral fallback silhouette only when the pack has no sprite; normal
        // rendering uses the pack palette. These colors are not a character identity.
        let path = silhouette()
        NSColor(calibratedRed: 0.07, green: 0.20, blue: 0.26, alpha: 0.95).setFill()
        path.fill()
        NSColor(calibratedRed: 0.34, green: 0.91, blue: 0.94, alpha: 1).setStroke()
        path.lineWidth = 2
        path.stroke()

        NSColor(calibratedRed: 0.98, green: 0.50, blue: 0.76, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 66, y: 154, width: 7, height: 5)).fill()
        NSBezierPath(ovalIn: NSRect(x: 88, y: 154, width: 7, height: 5)).fill()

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
        if !moved { onDragStart?() }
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
        let proposed = NSPoint(
            x: windowOrigin.x + current.x - start.x,
            y: windowOrigin.y + current.y - start.y
        )
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(current) }) ?? window.screen ?? NSScreen.main
        if let area = targetScreen?.visibleFrame {
            window.setFrameOrigin(MascotPositioning.clamped(proposed, in: area, size: window.frame.size))
        } else {
            window.setFrameOrigin(proposed)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard pressedAt != nil else { return }
        pressedAt = nil
        if moved {
            let recent = lastDragSample.map { event.timestamp - $0.time <= 0.08 } ?? false
            onRelease?(recent ? releaseVelocity : .zero)
        } else {
            onClick?()
        }
        lastDragSample = nil
        onPointerMove?()
    }
}
