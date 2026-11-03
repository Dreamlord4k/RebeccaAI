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
print("PASS: timer, hover, reset and four bubble placements")
