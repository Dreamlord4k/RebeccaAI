import CoreGraphics
import Foundation

public struct MascotMotionFrame: Equatable, Sendable {
    public let verticalOffset: CGFloat
    public let glowOpacity: CGFloat
    public let glitchOffset: CGFloat
}

public enum MascotMotion {
    public static func frame(liveliness: Int, quiet: Bool, reduceMotion: Bool, time: TimeInterval) -> MascotMotionFrame {
        let level = max(0, min(4, liveliness))
        guard level > 0, !quiet, !reduceMotion, time.isFinite else {
            return MascotMotionFrame(verticalOffset: 0, glowOpacity: 0, glitchOffset: 0)
        }
        let strength = CGFloat(level) / 4
        let offset = CGFloat(sin(time * 1.25)) * 1.5 * strength
        let glow = (0.10 + CGFloat((sin(time * 0.8) + 1) / 2) * 0.10) * strength
        let interval = [0.0, 120.0, 90.0, 60.0, 45.0][level]
        let cycle = time.truncatingRemainder(dividingBy: interval)
        let glitch: CGFloat = cycle >= 0 && cycle < 0.10 ? 0.65 * strength : 0
        return MascotMotionFrame(verticalOffset: offset, glowOpacity: glow, glitchOffset: glitch)
    }
}
