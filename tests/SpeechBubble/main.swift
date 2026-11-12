import CoreGraphics

var timer = SpeechBubbleTimer()
for _ in 0..<30 { precondition(!timer.advance(seconds: 0.1, hovered: false)) }
let paused = timer.remaining
for _ in 0..<100 { precondition(!timer.advance(seconds: 0.1, hovered: true)) }
precondition(timer.remaining == paused, "hover must pause countdown")
for _ in 0..<39 { precondition(!timer.advance(seconds: 0.1, hovered: false)) }
precondition(timer.advance(seconds: 0.2, hovered: false), "dismiss after seven seconds")
precondition(SpeechBubbleTimer().remaining == 7, "new phrase resets countdown")
var sleepTimer = SpeechBubbleTimer()
precondition(!sleepTimer.advance(seconds: 1, hovered: false))
precondition(sleepTimer.advance(seconds: 10, hovered: false), "sleep gap dismisses without accumulating min(dt)")
var pauseTimer = SpeechBubbleTimer()
precondition(!pauseTimer.advance(seconds: 20, hovered: true))
precondition(pauseTimer.remaining == 7, "hover pauses even a long gap")
let area = CGRect(x: -1280, y: -300, width: 1280, height: 800)
for x in [area.minX, area.maxX - 160] {
    for y in [area.minY, area.maxY - 200] {
        let mascot = CGRect(x: x, y: y, width: 160, height: 200)
        let bubble = SpeechBubblePlacement.frame(mascot: mascot, area: area)
        precondition(area.contains(bubble), "bubble outside visible display")
        precondition(!bubble.intersects(mascot), "bubble overlaps mascot")
    }
}
let wide = CGRect(x: 0, y: 0, width: 1440, height: 900)
let anchor = CGRect(x: 1280, y: 0, width: 160, height: 200)
let frames = PanelPlacement.frames(mascot: anchor, area: wide)
let oldBubble = SpeechBubblePlacement.frame(mascot: anchor, area: wide)
precondition(oldBubble.intersects(frames.hud), "fixture must reproduce HUD overlap")
let placed = SpeechBubblePlacement.frame(mascot: anchor, area: wide, avoiding: [frames.chat, frames.hud])
precondition(wide.contains(placed) && !placed.intersects(anchor) && !placed.intersects(frames.chat) && !placed.intersects(frames.hud))
for x in [wide.minX, wide.maxX - 160] {
    for y in [wide.minY, wide.maxY - 200] {
        let mascot = CGRect(x: x, y: y, width: 160, height: 200)
        let panels = PanelPlacement.frames(mascot: mascot, area: wide)
        let bubble = SpeechBubblePlacement.frame(mascot: mascot, area: wide, avoiding: [panels.chat, panels.hud])
        precondition(wide.contains(bubble) && !bubble.intersects(mascot) && !bubble.intersects(panels.chat) && !bubble.intersects(panels.hud))
    }
}
let secondScreen = CGRect(x: -1280, y: -300, width: 1280, height: 800)
let secondMascot = CGRect(x: -1280, y: -100, width: 160, height: 200)
let detachedChat = CGRect(x: -800, y: -200, width: 680, height: 640)
let secondPanels = PanelPlacement.frames(mascot: secondMascot, area: secondScreen)
let detachedBubble = SpeechBubblePlacement.frame(mascot: secondMascot, area: secondScreen,
                                                  avoiding: [detachedChat, secondPanels.hud])
precondition(secondScreen.contains(detachedBubble) && !detachedBubble.intersects(secondMascot))
precondition(!detachedBubble.intersects(detachedChat) && !detachedBubble.intersects(secondPanels.hud))
let translationTimer = SpeechBubbleTimer(seconds: 10)
precondition(translationTimer.remaining == 10, "translation timer starts from its own duration")
let translationSize = CGSize(width: 360, height: 132)
for x in [wide.minX, wide.maxX - 160] {
    for y in [wide.minY, wide.maxY - 200] {
        let mascot = CGRect(x: x, y: y, width: 160, height: 200)
        let panels = PanelPlacement.frames(mascot: mascot, area: wide)
        let bubble = SpeechBubblePlacement.frame(mascot: mascot, area: wide,
                                                 avoiding: [panels.chat, panels.hud], size: translationSize)
        precondition(wide.contains(bubble) && !bubble.intersects(mascot))
        precondition(!bubble.intersects(panels.chat) && !bubble.intersects(panels.hud))
        precondition(bubble.width <= translationSize.width && bubble.height <= translationSize.height)
    }
}
var factTimer = SpeechBubbleTimer(seconds: 15)
for _ in 0..<150 { precondition(!factTimer.advance(seconds: 0.1, hovered: false)) }
precondition(factTimer.advance(seconds: 0.1, hovered: false), "fact bubble dismisses after fifteen seconds")
let factSize = CGSize(width: 300, height: 92)
for x in [wide.minX, wide.maxX - 160] {
    for y in [wide.minY, wide.maxY - 200] {
        let mascot = CGRect(x: x, y: y, width: 160, height: 200)
        let panels = PanelPlacement.frames(mascot: mascot, area: wide)
        let bubble = SpeechBubblePlacement.frame(mascot: mascot, area: wide,
                                                 avoiding: [panels.chat, panels.hud], size: factSize)
        precondition(wide.contains(bubble) && !bubble.intersects(mascot))
        precondition(!bubble.intersects(panels.chat) && !bubble.intersects(panels.hud))
        precondition(bubble.width <= factSize.width && bubble.height <= factSize.height)
    }
}
print("PASS: timer, hover, reset and six bubble placements")
