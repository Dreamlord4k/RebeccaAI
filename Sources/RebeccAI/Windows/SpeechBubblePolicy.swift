import CoreGraphics

struct SpeechBubbleTimer {
    private(set) var remaining: Double = 7

    mutating func advance(seconds: Double, hovered: Bool) -> Bool {
        guard seconds.isFinite && seconds > 0 else { return remaining <= 0 }
        if !hovered { remaining = max(0, remaining - seconds) }
        return remaining <= 0
    }
}

enum SpeechBubblePlacement {
    static func frame(mascot: CGRect, area: CGRect) -> CGRect {
        let width = min(280, area.width), height = min(64, area.height)
        let x = min(max(mascot.midX - width / 2, area.minX), area.maxX - width)
        let above = mascot.maxY + 8
        let preferredY = above + height <= area.maxY ? above : mascot.minY - 8 - height
        let y = min(max(preferredY, area.minY), area.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
