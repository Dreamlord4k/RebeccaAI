import CoreGraphics
let areas=[CGRect(x:0,y:25,width:1440,height:875),CGRect(x:-1200,y:-800,width:1200,height:800),CGRect(x:0,y:0,width:640,height:480)]
for area in areas {
    for size in [CGSize(width:860,height:620),CGSize(width:860,height:860)] {
        let frame=ControlWindowLayout.frame(current:CGRect(x:area.maxX-300,y:area.minY,width:300,height:400),area:area,preferred:size)
        precondition(area.contains(frame))
        precondition(frame.size == CGSize(width:min(area.width,size.width),height:min(area.height,size.height)))
    }
}
print("PASS: control/model clamped at negative origins and short work areas")
