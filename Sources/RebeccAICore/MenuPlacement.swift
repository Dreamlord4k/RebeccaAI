import CoreGraphics

public enum MenuPlacement {
    public static func screenIndex(mascot: CGRect, screens: [CGRect]) -> Int? {
        guard !screens.isEmpty else { return nil }
        let center = CGPoint(x: mascot.midX, y: mascot.midY)
        if let containing = screens.firstIndex(where: { $0.contains(center) }) { return containing }
        let overlaps = screens.map { screen -> CGFloat in
            let intersection = screen.intersection(mascot)
            return intersection.isNull ? 0 : intersection.width * intersection.height
        }
        if let largest = overlaps.max(), largest > 0 { return overlaps.firstIndex(of: largest) }
        return screens.indices.min { a, b in
            func distance(_ rect: CGRect) -> CGFloat {
                let dx = max(rect.minX - center.x, 0, center.x - rect.maxX)
                let dy = max(rect.minY - center.y, 0, center.y - rect.maxY)
                return dx * dx + dy * dy
            }
            return distance(screens[a]) < distance(screens[b])
        }
    }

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
