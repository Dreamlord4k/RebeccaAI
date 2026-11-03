import CoreGraphics

enum ChatAttachmentPolicy {
    static let detachDistance: CGFloat = 40
    static let snapDistance: CGFloat = 80
    static let attachedSize = CGSize(width: 340, height: 480)
    static let detachedSize = CGSize(width: 680, height: 640)

    static func shouldDetach(from start: CGPoint, to point: CGPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) >= detachDistance
    }

    /// Drag-detach expands upward from the current top-left corner and stays
    /// inside the target screen.
    static func expandedFrame(from frame: CGRect, area: CGRect) -> CGRect {
        let size = CGSize(width: min(detachedSize.width, area.width),
                          height: min(detachedSize.height, area.height))
        let candidate = CGRect(x: frame.minX, y: frame.maxY - size.height,
                               width: size.width, height: size.height)
        return clamped(candidate, to: area)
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
