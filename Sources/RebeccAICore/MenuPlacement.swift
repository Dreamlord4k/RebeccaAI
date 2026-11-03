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

}
