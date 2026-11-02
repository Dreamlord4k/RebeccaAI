import CoreGraphics

enum ChatAttachmentPolicy {
    static let detachDistance: CGFloat = 40
    static let snapDistance: CGFloat = 80

    static func shouldDetach(from start: CGPoint, to point: CGPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) >= detachDistance
    }

    static func isNearSlot(_ frame: CGRect, slot: CGRect) -> Bool {
        hypot(frame.midX - slot.midX, frame.midY - slot.midY) <= snapDistance
    }

    static func clamped(_ frame: CGRect, to area: CGRect) -> CGRect {
        let width = min(frame.width, area.width), height = min(frame.height, area.height)
        return CGRect(x: min(max(frame.minX, area.minX), area.maxX - width),
                      y: min(max(frame.minY, area.minY), area.maxY - height),
                      width: width, height: height)
    }
}
