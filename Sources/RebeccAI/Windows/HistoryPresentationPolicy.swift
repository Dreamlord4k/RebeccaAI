import CoreGraphics

enum HistoryPresentationPolicy {
    enum Destination:Equatable { case expanded, center }
    static func destination(availableWidth:CGFloat)->Destination {
        availableWidth >= 640 ? .expanded : .center
    }
}
