import AppKit

/// A custom-chrome center hides on close and retains its settings state for reopening.
@MainActor
final class ControlCenterWindow: NSWindow {
    override var canBecomeKey: Bool { true }

    override func performClose(_ sender: Any?) {
        // Borderless windows have no standard close button; super would reject the action
        // before asking the delegate. Keep the existing delegate's close policy intact.
        guard delegate?.windowShouldClose?(self) != false else { return }
        orderOut(sender)
    }
}
