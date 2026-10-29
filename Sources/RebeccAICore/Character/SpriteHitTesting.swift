import CoreGraphics

public enum SpriteHitTesting {
    public static func pixel(at point: CGPoint, in rect: CGRect, width: Int, height: Int) -> (x: Int, y: Int)? {
        guard width > 0, height > 0, rect.width > 0, rect.height > 0,
              point.x >= rect.minX, point.x < rect.maxX, point.y >= rect.minY, point.y < rect.maxY else { return nil }
        let x = Int((point.x - rect.minX) / rect.width * CGFloat(width))
        let y = Int((rect.maxY - point.y) / rect.height * CGFloat(height))
        return (x, min(height - 1, y))
    }
    public static func isInteractive(alpha: CGFloat) -> Bool { alpha > 16.0 / 255.0 }
}
