import CoreGraphics
import Foundation

public struct MascotPosition: Codable, Equatable {
    public let displayID: UInt32
    public let x: Double
    public let y: Double

    public init(displayID: UInt32, x: Double, y: Double) {
        self.displayID = displayID
        self.x = x
        self.y = y
    }

    public var origin: CGPoint { CGPoint(x: x, y: y) }
    public var isValid: Bool { x.isFinite && y.isFinite }
}

public struct DisplayArea {
    public let id: UInt32
    public let workArea: CGRect

    public init(id: UInt32, workArea: CGRect) {
        self.id = id
        self.workArea = workArea
    }
}

public enum MascotPositioning {
    public static func fromLegacy(
        displayID: UInt32,
        x: Double,
        topY: Double,
        primaryTopY: Double,
        windowHeight: Double
    ) -> MascotPosition {
        MascotPosition(
            displayID: displayID,
            x: x,
            y: primaryTopY - topY - windowHeight
        )
    }

    public static func restored(
        _ saved: MascotPosition?,
        on displays: [DisplayArea],
        primaryID: UInt32,
        size: CGSize
    ) -> MascotPosition? {
        guard let primary = displays.first(where: { $0.id == primaryID }) ?? displays.first else {
            return nil
        }
        guard let saved, saved.isValid else {
            let origin = WindowPlacement.mascotOrigin(in: primary.workArea, size: size)
            return MascotPosition(displayID: primary.id, x: origin.x, y: origin.y)
        }
        let target = displays.first(where: { $0.id == saved.displayID }) ?? primary
        let origin = clamped(saved.origin, in: target.workArea, size: size)
        return MascotPosition(displayID: target.id, x: origin.x, y: origin.y)
    }

    public static func clamped(_ origin: CGPoint, in area: CGRect, size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(origin.x, area.minX), max(area.minX, area.maxX - size.width)),
            y: min(max(origin.y, area.minY), max(area.minY, area.maxY - size.height))
        )
    }
}
