import AppKit
import RebeccAICore
import SwiftUI

struct ChatInput: NSViewRepresentable {
    @Binding var text: String
    let submit: () -> Void
    let escape: () -> Void
    var accent: Color = .mint

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = InputTextView()
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 42)
        view.autoresizingMask = [.width]
        view.delegate = context.coordinator
        view.font = InterfaceTypography.shared.nsFont(InterfaceTypeScale.input)
        view.isRichText = false
        view.drawsBackground = false
        view.textColor = .white
        let accentColor = NSColor(accent)
        view.insertionPointColor = accentColor
        view.selectedTextAttributes = [
            .backgroundColor: accentColor.withAlphaComponent(0.38),
            .foregroundColor: NSColor.white,
        ]
        view.isVerticallyResizable = true
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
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
        guard view.string != text, !view.hasMarkedText() else { return }
        let previous = view.string
        let selection = view.selectedRange()
        view.string = text
        let length = (view.string as NSString).length
        if text.hasPrefix(previous) || previous.hasPrefix(text) {
            let location = min(selection.location, length)
            let selected = min(selection.length, max(0, length - location))
            view.setSelectedRange(NSRange(location: location, length: selected))
        } else {
            view.setSelectedRange(NSRange(location: length, length: 0))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatInput
        init(_ parent: ChatInput) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { parent.text = view.string }
        }
    }
}

final class InputTextView: NSTextView {
    var submit: (() -> Void)?
    var escape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags
        switch ChatInputKeyPolicy.action(keyCode: event.keyCode,
                                         shift: flags.contains(.shift),
                                         command: flags.contains(.command),
                                         option: flags.contains(.option),
                                         control: flags.contains(.control),
                                         hasMarkedText: hasMarkedText()) {
        case .submit: submit?()
        case .newline: insertNewline(nil)
        case .escape: escape?()
        case .passThrough: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.modifierFlags.contains(.command),
              !event.modifierFlags.contains(.control),
              !event.modifierFlags.contains(.option),
              let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch key {
        case "c": copy(nil); return true
        case "v": paste(nil); return true
        case "x": cut(nil); return true
        case "a": selectAll(nil); return true
        case "z":
            if event.modifierFlags.contains(.shift) { undoManager?.redo() }
            else { undoManager?.undo() }
            return true
        default: return false
        }
    }
}
