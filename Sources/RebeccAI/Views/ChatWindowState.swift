import AppKit
import SwiftUI

enum ChatDragPhase { case began, changed, ended }

@MainActor
final class ChatWindowState: ObservableObject {
    @Published var detached = false
    @Published var expanded = false
    var minimize: (() -> Void)?
    var showHistory:(()->Void)?
    var toggleMenu: (() -> Void)?
    var toggleAttachment: (() -> Void)?
    var toggleExpansion: (() -> Void)?
    var drag: ((ChatDragPhase, CGPoint) -> Void)?
}

struct ChatDragHandle: NSViewRepresentable {
    let drag: (ChatDragPhase, CGPoint) -> Void

    func makeNSView(context: Context) -> DragView {
        let view = DragView()
        view.setAccessibilityLabel("Перетащить чат")
        return view
    }

    func updateNSView(_ view: DragView, context: Context) { view.drag = drag }

    final class DragView: NSView {
        var drag: ((ChatDragPhase, CGPoint) -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { drag?(.began, NSEvent.mouseLocation) }
        override func mouseDragged(with event: NSEvent) { drag?(.changed, NSEvent.mouseLocation) }
        override func mouseUp(with event: NSEvent) { drag?(.ended, NSEvent.mouseLocation) }
    }
}
