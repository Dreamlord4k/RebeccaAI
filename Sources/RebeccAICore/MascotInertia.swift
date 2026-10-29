import CoreGraphics
import Foundation

public enum MascotInertia {
    public static let maximumDistance: CGFloat = 30

    public static func duration(for velocity: CGPoint) -> TimeInterval {
        let speed = hypot(velocity.x, velocity.y)
        guard speed.isFinite else { return 0.09 }
        return 0.09 + 0.09 * min(max((speed - 120) / 1080, 0), 1)
    }

    public static func target(
        from origin: CGPoint,
        velocity: CGPoint,
        in area: CGRect,
        size: CGSize,
        reduceMotion: Bool
    ) -> CGPoint {
        let start = MascotPositioning.clamped(origin, in: area, size: size)
        let speed = hypot(velocity.x, velocity.y)
        guard !reduceMotion, speed.isFinite, speed >= 120 else { return start }
        let seconds = min(0.04, maximumDistance / speed)
        let projected = MascotPositioning.clamped(
            CGPoint(x: start.x + velocity.x * seconds, y: start.y + velocity.y * seconds),
            in: area,
            size: size
        )
        let edgeX = velocity.x < 0 ? area.minX : max(area.minX, area.maxX - size.width)
        let edgeY = velocity.y < 0 ? area.minY : max(area.minY, area.maxY - size.height)
        let corner = CGPoint(x: edgeX, y: edgeY)
        if speed >= 400, abs(velocity.x) >= 100, abs(velocity.y) >= 100,
           abs(projected.x - edgeX) <= 12, abs(projected.y - edgeY) <= 12,
           hypot(corner.x - start.x, corner.y - start.y) <= maximumDistance {
            return corner
        }
        return projected
    }
}
