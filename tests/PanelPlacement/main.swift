import CoreGraphics
let areas = [CGRect(x: 0, y: 25, width: 1440, height: 875), CGRect(x: -1280, y: -300, width: 1280, height: 800), CGRect(x: 0, y: 0, width: 420, height: 400)]
var count = 0
for area in areas {
    for x in [area.minX, area.maxX - 160] {
        for y in [area.minY, area.maxY - 200] {
            let mascot = CGRect(x: x, y: y, width: 160, height: 200)
            let frames = PanelPlacement.frames(mascot: mascot, area: area)
            precondition(area.contains(frames.chat) && area.contains(frames.hud), "outside display")
            precondition(!frames.chat.intersects(frames.hud), "overlapping panels")
            if area.width >= 488 { precondition(!mascot.intersects(frames.chat) && !mascot.intersects(frames.hud), "covering mascot") }
            count += 1
        }
    }
}
let area = CGRect(x: 0, y: 0, width: 1440, height: 900)
let center = CGRect(x: 620, y: 0, width: 160, height: 200)
precondition(PanelPlacement.frames(mascot: center, area: area, preferredLeft: true).chatLeft)
precondition(!PanelPlacement.frames(mascot: center, area: area, preferredLeft: false).chatLeft)
let edge = CGRect(x: 1280, y: 0, width: 160, height: 200)
precondition(PanelPlacement.frames(mascot: edge, area: area, preferredLeft: false).chatLeft)
let disconnected = PanelPlacement.frames(mascot: CGRect(x: -1600, y: -400, width: 160, height: 200), area: area)
precondition(area.contains(disconnected.chat) && area.contains(disconnected.hud), "disconnected display")
let tinyArea = CGRect(x: 0, y: 0, width: 200, height: 180)
let tiny = PanelPlacement.frames(mascot: CGRect(x: 0, y: 0, width: 160, height: 200), area: tinyArea,
                                 chatSize: CGSize(width: 680, height: 640))
precondition(tinyArea.contains(tiny.chat) && tinyArea.contains(tiny.hud))
precondition(tiny.chat.width > 0 && tiny.chat.height > 0 && tiny.hud.width > 0 && tiny.hud.height > 0)
let screens = [area, CGRect(x: -1280, y: -300, width: 1280, height: 800)]
let onSecond = CGRect(x: -1200, y: -250, width: 160, height: 200)
precondition(MenuPlacement.screenIndex(mascot: onSecond, screens: screens) == 1)
let moved = PanelPlacement.frames(mascot: onSecond, area: screens[1])
precondition(screens[1].contains(moved.chat) && screens[1].contains(moved.hud), "second display")
let cardSize = CGSize(width: 260, height: 230)
precondition(PanelPlacement.containsInteractivePoint(CGPoint(x: 130, y: 100), size: cardSize, inset: 4))
precondition(!PanelPlacement.containsInteractivePoint(CGPoint(x: 2, y: 100), size: cardSize, inset: 4))
precondition(!PanelPlacement.containsInteractivePoint(CGPoint(x: 5, y: 225), size: cardSize, inset: 4))
precondition(!PanelPlacement.containsInteractivePoint(CGPoint(x: 255, y: 5), size: cardSize, inset: 4))
print("PASS: \(count) panel layouts")
// U10: preserve full-sized chat and telemetry when both fit on the same side.
let u10 = PanelPlacement.frames(mascot: edge, area: area, chatSize: CGSize(width: 420,height:720), hudSize: CGSize(width:320,height:320))
precondition(u10.chat.size == CGSize(width:420,height:720) && u10.hud.size == CGSize(width:320,height:320))
precondition(!u10.chat.intersects(u10.hud) && !u10.chat.intersects(edge) && !u10.hud.intersects(edge))
for screen in areas {
    let mascot = CGRect(x:screen.maxX-160,y:screen.minY,width:160,height:200)
    let f = PanelPlacement.frames(mascot:mascot,area:screen,chatSize:CGSize(width:420,height:720),hudSize:CGSize(width:320,height:320))
    precondition(screen.contains(f.chat) && screen.contains(f.hud) && !f.chat.intersects(f.hud))
}
