import AppKit
@preconcurrency import ApplicationServices

// Test scaffolding: prints relevant AX attributes for the running app.
// usage: AXDump <bundleID> [--print-selected]

let printSelected = CommandLine.arguments.contains("--print-selected")
let printTexts = CommandLine.arguments.contains("--texts")
let printAll = CommandLine.arguments.contains("--all")
let pressLabel: String? = {
    guard let index = CommandLine.arguments.firstIndex(of: "--press"),
          index + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[index + 1]
}()
let pressPrefix: String? = {
    guard let index = CommandLine.arguments.firstIndex(of: "--press-prefix"),
          index + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[index + 1]
}()
let pressRole: String? = {
    guard let index = CommandLine.arguments.firstIndex(of: "--press-role"),
          index + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[index + 1]
}()
let setText: String? = {
    guard let index = CommandLine.arguments.firstIndex(of: "--set-text"),
          index + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[index + 1]
}()
let focusRole: String? = {
    guard let index = CommandLine.arguments.firstIndex(of: "--focus-role"),
          index + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[index + 1]
}()
var pressed = false
var focused = false
var textWasSet = false
var longestSelected = ""

let bundleID = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "com.apple.Safari"
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
    print("app not running: \(bundleID)"); exit(3)
}
app.activate(options: [.activateAllWindows])
Thread.sleep(forTimeInterval: 1.0)
let appElement = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(appElement, 2.0)
_ = AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
_ = AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
Thread.sleep(forTimeInterval: 1.0)

func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}
func stringAttribute(_ element: AXUIElement, _ name: String) -> String? { copyAttribute(element, name) as? String }
func rangeAttribute(_ element: AXUIElement, _ name: String) -> CFRange? {
    guard let value = copyAttribute(element, name), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    var range = CFRange()
    return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
}
func settable(_ element: AXUIElement, _ name: String) -> Bool {
    var value = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(element, name as CFString, &value) == .success && value.boolValue
}

var count = 0
func walk(_ element: AXUIElement, depth: Int) {
    guard depth < 24, count < 3000 else { return }
    count += 1
    let role = stringAttribute(element, kAXRoleAttribute) ?? "?"
    if role == "AXMenuBar" || role == "AXMenu" { return }
    let subrole = stringAttribute(element, kAXSubroleAttribute) ?? "-"
    let value = stringAttribute(element, kAXValueAttribute)
    let selected = stringAttribute(element, kAXSelectedTextAttribute)
    if let selected, selected.count > longestSelected.count { longestSelected = selected }
    if printTexts, role == "AXStaticText", let value = stringAttribute(element, kAXValueAttribute) {
        print("TEXT: \(value)")
    }
    if printAll {
        let title = stringAttribute(element, kAXTitleAttribute) ?? ""
        let description = stringAttribute(element, kAXDescriptionAttribute) ?? ""
        let value = stringAttribute(element, kAXValueAttribute) ?? ""
        print("ALL d=\(depth) role=\(role) title=\(title) desc=\(description) value=\(value.prefix(80))")
    }
    if let pressLabel, !pressed, role == "AXButton",
       stringAttribute(element, kAXDescriptionAttribute) == pressLabel {
        let status = AXUIElementPerformAction(element, kAXPressAction as CFString)
        print("PRESS \(pressLabel) status=\(status)")
        pressed = true
    }
    if let pressPrefix, !pressed, role == "AXButton",
       (stringAttribute(element, kAXDescriptionAttribute) ?? "").hasPrefix(pressPrefix) {
        let status = AXUIElementPerformAction(element, kAXPressAction as CFString)
        print("PRESS-PREFIX \(pressPrefix) status=\(status)")
        pressed = true
    }
    if let pressRole, !pressed, role == pressRole {
        let status = AXUIElementPerformAction(element, kAXPressAction as CFString)
        print("PRESS-ROLE \(pressRole) status=\(status)")
        pressed = true
    }
    if let setText, !textWasSet, (role == "AXTextField" || role == "AXTextArea") {
        let status = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, setText as CFTypeRef)
        print("SET-TEXT \(setText) status=\(status)")
        textWasSet = true
    }
    if let focusRole, !focused, role == focusRole {
        let status = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        print("FOCUS-ROLE \(focusRole) status=\(status)")
        focused = true
    }
    let range = rangeAttribute(element, kAXSelectedTextRangeAttribute)
    let interesting = selected != nil || range != nil || settable(element, kAXSelectedTextRangeAttribute)
    if interesting {
        print("d=\(depth) role=\(role) sub=\(subrole) value=\(value?.count ?? -1) " +
              "selected=\(selected?.count ?? -1) range=\(range.map { "\($0.location)+\($0.length)" } ?? "-") " +
              "rangeSettable=\(settable(element, kAXSelectedTextRangeAttribute)) " +
              "textSettable=\(settable(element, kAXSelectedTextAttribute))")
    }
    if let children = copyAttribute(element, kAXChildrenAttribute) as? [AXUIElement] {
        for child in children.prefix(300) { walk(child, depth: depth + 1) }
    }
}
walk(appElement, depth: 0)
if let windows = copyAttribute(appElement, kAXWindowsAttribute) as? [AXUIElement] {
    for window in windows { walk(window, depth: 1) }
}
print("visited=\(count)")
if printSelected {
    print("---SELECTED---")
    print(longestSelected)
    print("---END---")
}
