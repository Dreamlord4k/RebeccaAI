import AppKit
import Carbon.HIToolbox

// Test scaffolding: types into the focused control of the frontmost app.
// usage: SendKeys <text> [--select-all]

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: SendKeys <text> [--select-all]\n".utf8))
    exit(2)
}
let text = CommandLine.arguments[1]
let source = CGEventSource(stateID: .combinedSessionState)

func sendKey(_ code: CGKeyCode, flags: CGEventFlags = []) {
    let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
    down?.flags = flags
    let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
    up?.flags = flags
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)
}

if CommandLine.arguments.contains("--select-all") {
    sendKey(CGKeyCode(kVK_ANSI_A), flags: .maskCommand)
    Thread.sleep(forTimeInterval: 0.15)
}

let utf16 = Array(text.utf16)
if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true) {
    down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
    down.post(tap: .cghidEventTap)
}
if let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
    up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
    up.post(tap: .cghidEventTap)
}
Thread.sleep(forTimeInterval: 0.2)
if !CommandLine.arguments.contains("--no-return") {
    sendKey(CGKeyCode(kVK_Return))
    Thread.sleep(forTimeInterval: 0.3)
}
