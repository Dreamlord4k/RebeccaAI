import AppKit
import CoreGraphics

// Test scaffolding: clicks a screen point (Quartz top-left coordinates).
// usage: ClickAt <x> <y>

guard CommandLine.arguments.count >= 3,
      let x = Double(CommandLine.arguments[1]),
      let y = Double(CommandLine.arguments[2]) else {
    FileHandle.standardError.write(Data("usage: ClickAt <x> <y>\n".utf8))
    exit(2)
}
let point = CGPoint(x: x, y: y)
if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                      mouseCursorPosition: point, mouseButton: .left) {
    move.post(tap: .cghidEventTap)
}
Thread.sleep(forTimeInterval: 0.35)
for type in [CGEventType.leftMouseDown, .leftMouseUp] {
    if let event = CGEvent(mouseEventSource: nil, mouseType: type,
                           mouseCursorPosition: point, mouseButton: .left) {
        event.post(tap: .cghidEventTap)
    }
    Thread.sleep(forTimeInterval: 0.05)
}
