import AppKit
import SwiftUI

struct ChatInput: NSViewRepresentable {
    @Binding var text: String
    let submit: () -> Void
    let escape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = InputTextView()
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 42)
        view.autoresizingMask = [.width]
        view.delegate = context.coordinator
        view.font = .systemFont(ofSize: 13)
        view.isRichText = false
        view.drawsBackground = false
        view.textColor = .white
        view.insertionPointColor = .white
        view.isVerticallyResizable = true
        view.textContainerInset = NSSize(width: 4, height: 4)
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel("Напишите сообщение")
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? InputTextView else { return }
        view.submit = submit
        view.escape = escape
        if view.string != text { view.string = text }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatInput
        init(_ parent: ChatInput) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { parent.text = view.string }
        }
    }
}

private final class InputTextView: NSTextView {
    var submit: (() -> Void)?
    var escape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 && !hasMarkedText() {
            if event.modifierFlags.contains(.shift) { insertNewline(nil) }
            else { submit?() }
        } else if event.keyCode == 53 && !hasMarkedText() { escape?() }
        else { super.keyDown(with: event) }
    }
}
