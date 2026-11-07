import CoreGraphics

enum ChatAttachmentPolicy {
    static let detachDistance: CGFloat = 40
    static let snapEnterDistance: CGFloat = 96
    static let snapExitDistance: CGFloat = 136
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

    static func detachedDragFrame(from frame: CGRect, start: CGPoint, point: CGPoint, area: CGRect) -> CGRect {
        let moved = frame.offsetBy(dx: point.x - start.x, dy: point.y - start.y)
        let size = CGSize(width: min(detachedSize.width, area.width), height: min(detachedSize.height, area.height))
        return CGRect(x: moved.minX, y: moved.maxY - size.height, width: size.width, height: size.height)
    }

    static func isNearSlot(_ frame: CGRect, slot: CGRect, alreadyNear: Bool = false) -> Bool {
        let left = hypot(frame.minX - slot.minX, frame.maxY - slot.maxY)
        let right = hypot(frame.maxX - slot.maxX, frame.maxY - slot.maxY)
        return min(left, right) <= (alreadyNear ? snapExitDistance : snapEnterDistance)
    }

    static func clamped(_ frame: CGRect, to area: CGRect) -> CGRect {
        let width = min(frame.width, area.width), height = min(frame.height, area.height)
        return CGRect(x: min(max(frame.minX, area.minX), area.maxX - width),
                      y: min(max(frame.minY, area.minY), area.maxY - height),
                      width: width, height: height)
    }
}
