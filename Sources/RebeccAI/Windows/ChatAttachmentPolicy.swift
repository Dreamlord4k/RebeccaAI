import CoreGraphics

enum ChatAttachmentPolicy {
    static let detachDistance: CGFloat = 40
    static let snapEnterMargin: CGFloat = 48
    static let snapExitMargin: CGFloat = 80
    static let attachedSize = CGSize(width: 340, height: 480)
    static let detachedSize = CGSize(width: 680, height: 640)

    static func shouldDetach(from start: CGPoint, to point: CGPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) >= detachDistance
    }

    /// Drag-detach expands upward from the current top-left corner and stays
    /// inside the target screen.
    static func expandedFrame(from frame: CGRect, area: CGRect, size preferred: CGSize = detachedSize) -> CGRect {
        let size = CGSize(width: min(preferred.width, area.width),
                          height: min(preferred.height, area.height))
        let candidate = CGRect(x: frame.minX, y: frame.maxY - size.height,
                               width: size.width, height: size.height)
        return clamped(candidate, to: area)
    }

    static func detachedDragFrame(from frame: CGRect, start: CGPoint, point: CGPoint, area: CGRect, size preferred: CGSize = detachedSize) -> CGRect {
        let moved = frame.offsetBy(dx: point.x - start.x, dy: point.y - start.y)
        let size = CGSize(width: min(preferred.width, area.width), height: min(preferred.height, area.height))
        return CGRect(x: moved.minX, y: moved.maxY - size.height, width: size.width, height: size.height)
    }

    static func isNearSlot(_ point: CGPoint, slot: CGRect, alreadyNear: Bool = false) -> Bool {
        let margin = alreadyNear ? snapExitMargin : snapEnterMargin
        return slot.insetBy(dx: -margin, dy: -margin).contains(point)
    }

    static func clamped(_ frame: CGRect, to area: CGRect) -> CGRect {
        let width = min(frame.width, area.width), height = min(frame.height, area.height)
        return CGRect(x: min(max(frame.minX, area.minX), area.maxX - width),
                      y: min(max(frame.minY, area.minY), area.maxY - height),
                      width: width, height: height)
    }
}
