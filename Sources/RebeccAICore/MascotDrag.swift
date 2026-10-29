import CoreGraphics

public enum MascotDrag {
    public static let threshold: CGFloat = 6

    public static func hasStarted(from start: CGPoint, to current: CGPoint) -> Bool {
        hypot(current.x - start.x, current.y - start.y) >= threshold
    }
}
