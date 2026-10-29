import CoreGraphics

public enum WindowPlacement {
    public static func mascotOrigin(
        in workArea: CGRect,
        size: CGSize = CGSize(width: 160, height: 200),
        inset: CGFloat = 16
    ) -> CGPoint {
        CGPoint(
            x: workArea.maxX - size.width - inset,
            y: workArea.minY + inset
        )
    }
}
