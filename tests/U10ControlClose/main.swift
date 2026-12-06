import AppKit

@MainActor
final class CloseDelegate: NSObject, NSWindowDelegate {
    var calls = 0
    var hide = false
    func windowShouldClose(_ window: NSWindow) -> Bool {
        calls += 1
        if hide { window.orderOut(nil) }
        return false
    }
}

@main
struct ControlCloseChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        let window = ControlCenterWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.borderless, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        precondition(window.standardWindowButton(.closeButton) == nil)
        let content = NSView()
        window.contentView = content
        window.makeKeyAndOrderFront(nil)
        precondition(window.isVisible)
        window.performClose(nil)
        precondition(!window.isVisible, "custom close must hide a borderless center")
        window.makeKeyAndOrderFront(nil)
        precondition(window.isVisible && window.contentView === content, "reopening retains the same settings content")
        let delegate = CloseDelegate()
        window.delegate = delegate
        window.performClose(nil)
        precondition(delegate.calls == 1 && window.isVisible, "delegate veto must be honored")
        delegate.hide = true
        window.performClose(nil)
        precondition(delegate.calls == 2 && !window.isVisible, "existing application delegate hides the center")
        window.makeKeyAndOrderFront(nil)
        precondition(window.isVisible && window.contentView === content)
        window.orderOut(nil)
        print("PASS: borderless center close, delegate policy and reopening without content loss")
    }
}
