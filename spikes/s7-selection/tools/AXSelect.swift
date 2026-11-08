import AppKit
@preconcurrency import ApplicationServices
import CryptoKit

// Test scaffolding: selects a range inside the largest AX element that accepts
// AXSelectedTextRange and reports a hash of the expected substring.
// usage: AXSelect <bundleID> <start> <length>

guard CommandLine.arguments.count >= 4 else {
    FileHandle.standardError.write(Data("usage: AXSelect <bundleID> <start> <length>\n".utf8))
    exit(2)
}
let bundleID = CommandLine.arguments[1]
let start = Int(CommandLine.arguments[2]) ?? 0
let length = Int(CommandLine.arguments[3]) ?? 200

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
    FileHandle.standardError.write(Data("app not running: \(bundleID)\n".utf8))
    exit(3)
}
app.activate(options: [.activateAllWindows])
Thread.sleep(forTimeInterval: 0.5)

let appElement = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(appElement, 2.0)

func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
    copyAttribute(element, name) as? String
}

func digest(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

var candidates: [(AXUIElement, String, String)] = []
var budget = 6000

func walk(_ element: AXUIElement, depth: Int) {
    guard depth < 20, budget > 0 else { return }
    budget -= 1
    let role = stringAttribute(element, kAXRoleAttribute) ?? "?"
    if let value = stringAttribute(element, kAXValueAttribute), value.count >= start + length {
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextRangeAttribute as CFString, &settable) == .success,
           settable.boolValue {
            candidates.append((element, role, value))
        }
    }
    if let children = copyAttribute(element, kAXChildrenAttribute) as? [AXUIElement] {
        for child in children.prefix(300) { walk(child, depth: depth + 1) }
    }
}

walk(appElement, depth: 0)

guard let best = candidates.max(by: { $0.2.count < $1.2.count }) else {
    FileHandle.standardError.write(Data("no settable selected-text-range element\n".utf8))
    exit(4)
}

let text = best.2 as NSString
let location = min(start, text.length)
let safeLength = min(length, text.length - location)
var range = CFRange(location: location, length: safeLength)
let rangeValue = AXValueCreate(.cfRange, &range)!
let status = AXUIElementSetAttributeValue(best.0, kAXSelectedTextRangeAttribute as CFString, rangeValue)
Thread.sleep(forTimeInterval: 0.4)
let selected = stringAttribute(best.0, kAXSelectedTextAttribute) ?? ""
let expected = text.substring(with: NSRange(location: location, length: safeLength))
FileHandle.standardError.write(Data("select role=\(best.1) valueChars=\(text.length) range=\(location)+\(safeLength) status=\(status) selectedChars=\(selected.count) expectedSha=\(digest(expected)) selectedSha=\(digest(selected))\n".utf8))
Thread.sleep(forTimeInterval: 0.5)
