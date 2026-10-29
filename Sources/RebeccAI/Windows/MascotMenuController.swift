import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class MascotMenuController {
    private var panel: NSPanel?
    private let mascot: NSPanel
    private let openCenter: () -> Void
    private let services: ToolServices

    init(mascot: NSPanel, services: ToolServices, openCenter: @escaping () -> Void) {
        self.mascot = mascot
        self.services = services
        self.openCenter = openCenter
    }

    func toggle() {
        if panel != nil { dismiss(); return }
        let area = (mascot.screen ?? NSScreen.main)?.visibleFrame ?? mascot.frame
        let frame = MenuPlacement.frame(mascot: mascot.frame, area: area, size: CGSize(width: 320, height: 360))
        let window = MenuPanel(contentRect: frame, styleMask: [.titled, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        window.title = "Меню маскота"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = mascot.collectionBehavior
        window.onDismiss = { [weak self] in self?.dismiss() }
        window.contentView = NSHostingView(rootView: MascotMenuView(
            openCenter: { [weak self] in self?.dismiss(); self?.openCenter() },
            dismiss: { [weak self] in self?.dismiss() }, services: services
        ))
        panel = window
        window.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        if panel != nil { services.cancel() }
        panel?.close()
        panel = nil
    }
}

private final class MenuPanel: NSPanel {
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }
}
