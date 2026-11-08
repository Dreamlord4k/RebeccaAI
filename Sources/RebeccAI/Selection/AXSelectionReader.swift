import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox

struct AXProbe {
    var trusted = false
    var frontmostPID: pid_t = 0
    var frontmostName = ""
    var frontmostBundleID = ""
    var focusedElement: AXUIElement?
    var focusedElementPID: pid_t = 0
    var role: String?
    var subrole: String?
    var selectedText: String?
    var selectedRangeLength = 0
    var secureInput = false

    var isSecureField: Bool {
        subrole == "AXSecureTextField" || role == "AXSecureTextField"
    }

    var frontmostMatchesFocus: Bool {
        frontmostPID != 0 && focusedElementPID == frontmostPID
    }

    var isOwnApplication: Bool {
        frontmostPID == getpid()
    }
}

enum AXSelectionReader {
    static func isTrusted(prompt: Bool = false) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func read() -> AXProbe {
        var result = AXProbe()
        result.trusted = AXIsProcessTrusted()
            && ProcessInfo.processInfo.environment["REBECCAI_FORCE_NO_AX"] != "1"
        result.secureInput = IsSecureEventInputEnabled()

        guard let app = NSWorkspace.shared.frontmostApplication else { return result }
        result.frontmostPID = app.processIdentifier
        result.frontmostName = app.localizedName ?? "?"
        result.frontmostBundleID = app.bundleIdentifier ?? "?"
        guard result.trusted else { return result }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        guard let focused = copyElement(appElement, kAXFocusedUIElementAttribute) else {
            return result
        }
        result.focusedElement = focused
        result.focusedElementPID = pid(of: focused) ?? 0
        result.role = copyString(focused, kAXRoleAttribute)
        result.subrole = copyString(focused, kAXSubroleAttribute)

        // WebKit/PDF hosts often expose the selection on an ancestor of the
        // keyboard-focused element.
        var candidates: [AXUIElement] = [focused]
        var current: AXUIElement? = focused
        for _ in 0..<4 {
            guard let parent = copyElement(current!, kAXParentAttribute) else { break }
            candidates.append(parent)
            current = parent
        }

        for candidate in candidates {
            if result.subrole == nil || result.role == nil {
                result.role = result.role ?? copyString(candidate, kAXRoleAttribute)
                result.subrole = result.subrole ?? copyString(candidate, kAXSubroleAttribute)
            }
            if result.subrole == "AXSecureTextField" || result.role == "AXSecureTextField" {
                break
            }
            if let range = copyRange(candidate, kAXSelectedTextRangeAttribute) {
                result.selectedRangeLength = range.length
            }
            if let text = copyString(candidate, kAXSelectedTextAttribute), !text.isEmpty {
                result.selectedText = text
                if result.selectedRangeLength == 0,
                   let range = copyRange(candidate, kAXSelectedTextRangeAttribute) {
                    result.selectedRangeLength = range.length
                }
                break
            }
            if let range = copyRange(candidate, kAXSelectedTextRangeAttribute), range.length > 0,
               let value = copyString(candidate, kAXValueAttribute),
               let slice = substring(value, range: range), !slice.isEmpty {
                result.selectedText = slice
                result.selectedRangeLength = range.length
                break
            }
        }
        return result
    }

    private static func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func copyString(_ element: AXUIElement, _ name: String) -> String? {
        guard let value = copyAttribute(element, name), CFGetTypeID(value) == CFStringGetTypeID() else {
            return nil
        }
        return value as? String
    }

    private static func copyElement(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = copyAttribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private static func copyRange(_ element: AXUIElement, _ name: String) -> CFRange? {
        guard let value = copyAttribute(element, name), CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cfRange else { return nil }
        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range), range.location >= 0, range.length >= 0 else {
            return nil
        }
        return range
    }

    private static func substring(_ value: String, range: CFRange) -> String? {
        let text = value as NSString
        guard range.length > 0, range.location <= text.length,
              range.location + range.length <= text.length else { return nil }
        return text.substring(with: NSRange(location: range.location, length: range.length))
    }

    private static func pid(of element: AXUIElement) -> pid_t? {
        var value: pid_t = 0
        guard AXUIElementGetPid(element, &value) == .success else { return nil }
        return value
    }
}
