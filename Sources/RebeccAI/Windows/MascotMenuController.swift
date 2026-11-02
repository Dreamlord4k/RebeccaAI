import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class MascotMenuController: NSObject {
    private var panel: NSPanel?
    private var hud: NSPanel?
    private var metrics: MenuMetricsModel?
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var preferredChatLeft: Bool?
    private let mascot: NSPanel
    private let openCenter: () -> Void
    private let services: ToolServices
    private let chat: ChatViewModel

    init(mascot: NSPanel, services: ToolServices, chat: ChatViewModel, openCenter: @escaping () -> Void) {
        self.mascot = mascot
        self.services = services
        self.chat = chat
        self.openCenter = openCenter
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(reposition), name: NSWindow.didMoveNotification, object: mascot)
        NotificationCenter.default.addObserver(self, selector: #selector(reposition), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func toggle() {
        if panel != nil { dismiss(); return }
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        let screen = index.map { screens[$0] } ?? mascot.screen ?? NSScreen.main
        let area = screen?.visibleFrame ?? mascot.frame
        let window = MenuPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 480),
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false, screen: screen)
        window.title = "Чат"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = mascot.collectionBehavior
        window.onDismiss = { [weak self] in self?.dismiss() }
        let metrics = MenuMetricsModel()
        self.metrics = metrics
        let hosting = NSHostingView(rootView: MascotMenuView(
            dismiss: { [weak self] in self?.dismiss() }, services: services, approvals: services.approvals, chat: chat))
        hosting.sizingOptions = []
        window.contentView = hosting
        panel = window
        services.approvals.inlineEnabled = true
        let hud = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 360),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hud.isOpaque = false
        hud.backgroundColor = .clear
        hud.hasShadow = false
        hud.level = .floating
        hud.hidesOnDeactivate = false
        hud.collectionBehavior = mascot.collectionBehavior
        hud.contentView = NSHostingView(rootView: MascotHUDView(services: services, metrics: metrics,
            openCenter: { [weak self] in self?.dismiss(); self?.openCenter() }))
        self.hud = hud
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.updateHitTesting()
            return event
        }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.updateHitTesting()
        }
        placePanels(area: area)
        updateHitTesting()
        hud.orderFront(nil)
        metrics.start(energySaving: services.settings?.energy.enabled ?? true) { [weak services] in
            await services?.modelStatus() ?? .unknown
        }
        window.makeKeyAndOrderFront(nil)
    }

    func show() {
        if let panel { panel.makeKeyAndOrderFront(nil) }
        else { toggle() }
    }

    func dismiss() {
        if panel != nil {
            services.approvals.cancelInline()
            services.approvals.inlineEnabled = false
            chat.cancel()
            services.cancel()
        }
        metrics?.stop()
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        localMouseMonitor = nil
        globalMouseMonitor = nil
        metrics = nil
        panel?.close()
        panel = nil
        hud?.close()
        hud = nil
        preferredChatLeft = nil
    }

    @objc private func reposition() {
        guard panel != nil else { return }
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        guard let screen = index.map({ screens[$0] }) ?? mascot.screen ?? NSScreen.main else { return }
        placePanels(area: screen.visibleFrame)
    }

    private func placePanels(area: CGRect) {
        guard let panel, let hud else { return }
        let frames = PanelPlacement.frames(mascot: mascot.frame, area: area, preferredLeft: preferredChatLeft)
        preferredChatLeft = frames.chatLeft
        panel.setFrame(frames.chat, display: true)
        hud.setFrame(frames.hud, display: true)
    }

    private func updateHitTesting() {
        if let panel { updateHitTesting(panel, inset: 0) }
        if let hud { updateHitTesting(hud, inset: 4) }
    }

    private func updateHitTesting(_ window: NSWindow, inset: CGFloat) {
        let point = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        window.ignoresMouseEvents = !PanelPlacement.containsInteractivePoint(point, size: window.frame.size, inset: inset)
    }
}

private final class MenuPanel: NSPanel {
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }
}
