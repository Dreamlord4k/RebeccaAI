import AppKit
import RebeccAICore
import SwiftUI

struct ChatInput: NSViewRepresentable {
    @Binding var text: String
    let submit: () -> Void
    let escape: () -> Void
    var accent: Color = .mint
    var onFiles: ([URL]) -> Void = { _ in }
    var onImageData: (Data, String) -> Void = { _, _ in }
    var onSelectionChange: (NSRange) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = InputTextView()
        view.frame = NSRect(x: 0, y: 0, width: 200, height: ChatInputSizing.minimumHeight)
        view.autoresizingMask = [.width]
        view.delegate = context.coordinator
        view.font = InterfaceTypography.shared.nsFont(InterfaceTypeScale.input, weight: Redesign.enabled ? 600 : 400)
        view.isRichText = false
        view.drawsBackground = false
        view.textColor = Redesign.enabled ? NSColor(DesignTokens.current.color("color.text.primary")) : .white
        let accentColor = NSColor(accent)
        view.insertionPointColor = accentColor
        view.selectedTextAttributes = [
            .backgroundColor: accentColor.withAlphaComponent(0.38),
            .foregroundColor: NSColor.white,
        ]
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.textContainerInset = NSSize(width: 4, height: 4)
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel("Напишите сообщение")
        view.onFiles = onFiles
        view.onImageData = onImageData
        view.onSelectionChange = onSelectionChange
        view.registerForDraggedTypes([.fileURL, .png, .tiff])
        let scroll = InputScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = view
        return scroll
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        let width = max(1, proposal.width ?? 200)
        let font = InterfaceTypography.shared.nsFont(InterfaceTypeScale.input, weight: Redesign.enabled ? 600 : 400)
        return CGSize(width: width, height: ChatInputSizing.height(text: text, width: width, font: font))
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? InputTextView else { return }
        view.isEditable = context.environment.isEnabled
        view.submit = submit
        view.escape = escape
        view.onFiles = onFiles
        view.onImageData = onImageData
        view.onSelectionChange = onSelectionChange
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

        func textViewDidChangeSelection(_ notification: Notification) {
            if let view = notification.object as? NSTextView {
                parent.onSelectionChange(view.selectedRange())
            }
        }
    }
}

private final class InputScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let view = documentView as? NSTextView else { return }
        let width = contentSize.width
        if width > 0 && abs(view.frame.width - width) > 0.5 {
            view.setFrameSize(NSSize(width: width, height: view.frame.height))
        }
    }
}

final class InputTextView: NSTextView {
    var submit: (() -> Void)?
    var escape: (() -> Void)?
    var onFiles: (([URL]) -> Void)?
    var onImageData: ((Data, String) -> Void)?
    var onSelectionChange: ((NSRange) -> Void)?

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

    override func paste(_ sender: Any?) {
        if handlePasteboard(NSPasteboard.general, requireURLs: false) { return }
        super.paste(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasAttachmentPayload(sender.draggingPasteboard) { return .copy }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if handlePasteboard(sender.draggingPasteboard, requireURLs: false) { return true }
        return super.performDragOperation(sender)
    }

    private func hasAttachmentPayload(_ pasteboard: NSPasteboard) -> Bool {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? []
        return !urls.isEmpty || pasteboard.data(forType: .png) != nil || pasteboard.data(forType: .tiff) != nil
    }

    private func handlePasteboard(_ pasteboard: NSPasteboard, requireURLs: Bool) -> Bool {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? [])
            .map { $0 as URL }
        if !urls.isEmpty {
            onFiles?(urls)
            return true
        }
        if requireURLs { return false }
        if let png = pasteboard.data(forType: .png) {
            onImageData?(png, "Вставленное изображение.png")
            return true
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            onImageData?(png, "Вставленное изображение.png")
            return true
        }
        return false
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
