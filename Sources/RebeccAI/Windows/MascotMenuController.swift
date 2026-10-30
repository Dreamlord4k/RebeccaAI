import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class MascotMenuController {
    private var panel: NSPanel?
    private var metrics: MenuMetricsModel?
    private let mascot: NSPanel
    private let openCenter: () -> Void
    private let services: ToolServices
    private let chat: ChatViewModel

    init(mascot: NSPanel, services: ToolServices, chat: ChatViewModel, openCenter: @escaping () -> Void) {
        self.mascot = mascot
        self.services = services
        self.chat = chat
        self.openCenter = openCenter
    }

    func toggle() {
        if panel != nil { dismiss(); return }
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        let screen = index.map { screens[$0] } ?? mascot.screen ?? NSScreen.main
        let area = screen?.visibleFrame ?? mascot.frame
        let window = MenuPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 480),
                               styleMask: [.titled, .nonactivatingPanel],
                               backing: .buffered, defer: false, screen: screen)
        let frame = MenuPlacement.frame(mascot: mascot.frame, area: area, size: window.frame.size)
        window.setFrame(frame, display: false)
        window.title = "Меню маскота"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = mascot.collectionBehavior
        window.onDismiss = { [weak self] in self?.dismiss() }
        let metrics = MenuMetricsModel()
        self.metrics = metrics
        let hosting = NSHostingView(rootView: MascotMenuView(
            openCenter: { [weak self] in self?.dismiss(); self?.openCenter() },
            dismiss: { [weak self] in self?.dismiss() }, services: services, metrics: metrics, chat: chat
        ))
        hosting.sizingOptions = []
        window.contentView = hosting
        panel = window
        metrics.start(energySaving: services.settings?.energy.enabled ?? true)
        window.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        if panel != nil { services.cancel() }
        metrics?.stop()
        metrics = nil
        panel?.close()
        panel = nil
    }
}

private final class MenuPanel: NSPanel {
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }
}
