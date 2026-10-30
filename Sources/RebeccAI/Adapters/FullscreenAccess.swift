import AppKit
@preconcurrency import ApplicationServices
import RebeccAICore

@MainActor
enum FullscreenAccess {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func current() -> FullscreenState {
        guard isTrusted, let application = NSWorkspace.shared.frontmostApplication else { return .unknown }
        let element = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.1)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return .unknown }
        let window = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(window, 0.1)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &value) == .success,
              let value, CFGetTypeID(value) == CFBooleanGetTypeID() else { return .unknown }
        return CFBooleanGetValue((value as! CFBoolean)) ? .fullscreen : .windowed
    }
}
