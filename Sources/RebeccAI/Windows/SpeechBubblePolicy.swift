import CoreGraphics

struct SpeechBubbleTimer {
    private(set) var remaining: Double

    init(seconds: Double = 7) {
        remaining = max(0, seconds)
    }

    mutating func advance(seconds: Double, hovered: Bool) -> Bool {
        guard seconds.isFinite && seconds > 0 else { return remaining <= 0 }
        if !hovered { remaining = max(0, remaining - seconds) }
        return remaining <= 0
    }
}

enum SpeechBubblePlacement {
    static func frame(mascot: CGRect, area: CGRect, avoiding obstacles: [CGRect] = [],
                      size: CGSize = CGSize(width: 280, height: 64)) -> CGRect {
        let width = min(size.width, area.width), height = min(size.height, area.height)
        let x = min(max(mascot.midX - width / 2, area.minX), area.maxX - width)
        let above = mascot.maxY + 8
        let preferredY = above + height <= area.maxY ? above : mascot.minY - 8 - height
        let y = min(max(preferredY, area.minY), area.maxY - height)
        let preferred = CGRect(x: x, y: y, width: width, height: height)
        let blockers = obstacles.filter { $0.intersects(area) } + [mascot]
        let xs = [preferred.minX, area.minX, area.maxX - width] + blockers.flatMap { [$0.minX - width - 8, $0.maxX + 8] }
        let ys = [preferred.minY, area.minY, area.maxY - height] + blockers.flatMap { [$0.minY - height - 8, $0.maxY + 8] }
        var best = preferred
        var bestOverlap = CGFloat.greatestFiniteMagnitude
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for candidateX in xs {
            for candidateY in ys {
                let candidate = CGRect(x: min(max(candidateX, area.minX), area.maxX - width),
                                       y: min(max(candidateY, area.minY), area.maxY - height),
                                       width: width, height: height)
                let overlap = blockers.reduce(CGFloat.zero) { total, blocker in
                    let intersection = candidate.intersection(blocker)
                    return total + (intersection.isNull ? 0 : intersection.width * intersection.height)
                }
                let distance = hypot(candidate.midX - preferred.midX, candidate.midY - preferred.midY)
                if overlap < bestOverlap || (overlap == bestOverlap && distance < bestDistance) {
                    best = candidate; bestOverlap = overlap; bestDistance = distance
                }
            }
        }
        return best
    }
}
