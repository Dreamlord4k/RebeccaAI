import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox

// Test scaffolding only: fills a text element with synthetic text, selects a
// substring through Accessibility and presses the S7 hotkey. It never reads
// the clipboard or the captured selection.

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: SelectionFixture <bundleID> [<text> <substring>] [--race|--switch|--select-all]\n".utf8))
    exit(2)
}
let bundleID = CommandLine.arguments[1]
let race = CommandLine.arguments.contains("--race")
let switchFocus = CommandLine.arguments.contains("--switch")
let selectAll = CommandLine.arguments.contains("--select-all")
let focusPage = CommandLine.arguments.contains("--focus-page")
let combo2 = CommandLine.arguments.contains("--combo2")
let hasTextArgs = !selectAll && CommandLine.arguments.count >= 4
    && !CommandLine.arguments[2].hasPrefix("--")
let postOnly = !hasTextArgs && !selectAll
if !postOnly && !selectAll && !hasTextArgs {
    FileHandle.standardError.write(Data("usage: SelectionFixture <bundleID> <text> <substring>\n".utf8))
    exit(2)
}
let fullText = hasTextArgs ? CommandLine.arguments[2] : ""
let marker = hasTextArgs ? CommandLine.arguments[3] : ""

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
    FileHandle.standardError.write(Data("app not running: \(bundleID)\n".utf8))
    exit(3)
}
app.activate(options: [.activateAllWindows])

let appElement = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(appElement, 1.0)

func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
    copyAttribute(element, name) as? String
}

func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = copyAttribute(element, name),
          CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

func findTextElement(_ element: AXUIElement, depth: Int = 0, budget: inout Int) -> AXUIElement? {
    guard depth < 16, budget > 0 else { return nil }
    budget -= 1
    let role = stringAttribute(element, kAXRoleAttribute)
    if role == "AXTextArea" || role == "AXTextField" { return element }
    guard let children = copyAttribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
    for child in children.prefix(200) {
        if let found = findTextElement(child, depth: depth + 1, budget: &budget) { return found }
    }
    return nil
}

let windows = copyAttribute(appElement, kAXWindowsAttribute) as? [AXUIElement] ?? []
var budget = 4000
var textElement: AXUIElement?
for window in windows {
    if let found = findTextElement(window, budget: &budget) { textElement = found; break }
}

if !postOnly && !selectAll {
    guard let element = textElement else {
        FileHandle.standardError.write(Data("text element not found\n".utf8))
        exit(4)
    }

    let markerRange = marker.isEmpty
        ? NSRange(location: 0, length: 0)
        : (fullText as NSString).range(of: marker)
    guard markerRange.location != NSNotFound else {
        FileHandle.standardError.write(Data("marker not found in text\n".utf8))
        exit(5)
    }

    AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, fullText as CFTypeRef)
    AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString,
                                 AXValueCreate(.cfRange, [CFRange(location: markerRange.location,
                                                                 length: markerRange.length)])!)

    // Let the host apply value and selection before the hotkey.
    Thread.sleep(forTimeInterval: 0.35)
}

let source = CGEventSource(stateID: .combinedSessionState)
if focusPage {
    let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_F6), keyDown: true)
    let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_F6), keyDown: false)
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.25)
}
if selectAll {
    let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_A), keyDown: true)
    down?.flags = .maskCommand
    let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_A), keyDown: false)
    up?.flags = .maskCommand
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.3)
}
let hotkeyKey = combo2 ? CGKeyCode(kVK_ANSI_K) : CGKeyCode(kVK_ANSI_T)
let hotkeyFlags: CGEventFlags = combo2 ? [.maskControl, .maskAlternate] : [.maskCommand, .maskAlternate]
let down = CGEvent(keyboardEventSource: source, virtualKey: hotkeyKey, keyDown: true)
down?.flags = hotkeyFlags
let up = CGEvent(keyboardEventSource: source, virtualKey: hotkeyKey, keyDown: false)
up?.flags = hotkeyFlags
down?.post(tap: .cghidEventTap)
up?.post(tap: .cghidEventTap)
if switchFocus {
    Thread.sleep(forTimeInterval: 0.05)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = ["-a", "Finder"]
    try? process.run()
    process.waitUntilExit()
    Thread.sleep(forTimeInterval: 0.25)
    let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
    FileHandle.standardError.write(Data("fixture: focus switch requested, frontmost=\(front)\n".utf8))
}

if race {
    Thread.sleep(forTimeInterval: 0.15)
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString("USER COPY RACE", forType: .string)
    FileHandle.standardError.write(Data("fixture: user copy injected\n".utf8))
}

FileHandle.standardError.write(Data("fixture: app=\(bundleID) chars=\(fullText.count) selected=\(marker.count) hotkey=posted\n".utf8))
Thread.sleep(forTimeInterval: 0.6)
