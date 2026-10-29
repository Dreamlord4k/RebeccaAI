import CoreGraphics

public enum MenuPlacement {
    public static func frame(mascot: CGRect, area: CGRect, size: CGSize, gap: CGFloat = 8) -> CGRect {
        let width = min(size.width, area.width)
        let height = min(size.height, area.height)
        let left = mascot.minX - gap - width
        let right = mascot.maxX + gap
        let preferredX = left >= area.minX ? left : right
        let x = min(max(preferredX, area.minX), area.maxX - width)
        let y = min(max(mascot.midY - height / 2, area.minY), area.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
