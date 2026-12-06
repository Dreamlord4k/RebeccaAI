import CoreGraphics

enum ControlWindowLayout {
    static func frame(current:CGRect,area:CGRect,preferred:CGSize) -> CGRect {
        let size=CGSize(width:min(area.width,preferred.width),height:min(area.height,preferred.height))
        return CGRect(x:min(max(current.midX-size.width/2,area.minX),area.maxX-size.width),
                      y:min(max(current.maxY-size.height,area.minY),area.maxY-size.height),
                      width:size.width,height:size.height)
    }
}
