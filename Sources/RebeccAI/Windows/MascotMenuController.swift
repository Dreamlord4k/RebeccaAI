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
    private let chatWindowState = ChatWindowState()
    private var dragStart: CGPoint?
    private var dragFrame: CGRect?
    private var nearSlot = false
    private var ghost: NSPanel?
    private var landing: Task<Void, Never>?
    private let mascot: NSPanel
    private let openCenter: () -> Void
    private let services: ToolServices
    private let chat: ChatViewModel
    var onPanelsChanged: (() -> Void)?
    var isVisible: Bool { panel?.isVisible == true || hud?.isVisible == true }
    var visibleFrames: [CGRect] { [panel, hud].compactMap { $0?.isVisible == true ? $0?.frame : nil } }

    init(mascot: NSPanel, services: ToolServices, chat: ChatViewModel, openCenter: @escaping () -> Void) {
        self.mascot = mascot
        self.services = services
        self.chat = chat
        self.openCenter = openCenter
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(reposition), name: NSWindow.didMoveNotification, object: mascot)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        chatWindowState.toggleAttachment = { [weak self] in self?.toggleAttachment() }
        chatWindowState.toggleExpansion = { [weak self] in self?.toggleExpansion() }
        chatWindowState.drag = { [weak self] phase, point in self?.handleDrag(phase, point: point) }
    }

    func toggle() {
        if panel != nil {
            if chatWindowState.detached { toggleHUD() } else { dismiss() }
            return
        }
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        let screen = index.map { screens[$0] } ?? mascot.screen ?? NSScreen.main
        let area = screen?.visibleFrame ?? mascot.frame
        let window = MenuPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 480),
                               styleMask: [.borderless, .nonactivatingPanel, .resizable],
                               backing: .buffered, defer: false, screen: screen)
        window.title = "Чат"
        window.contentMinSize = NSSize(width: min(300, area.width), height: min(360, area.height))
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
            dismiss: { [weak self] in self?.dismiss() }, services: services, approvals: services.approvals, chat: chat, windowState: chatWindowState))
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
            openCenter: { [weak self] in self?.openCenter() }))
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
        metrics.start(energySaving: services.settings?.energy.enabled ?? true, status: { [weak services] in
            await services?.modelStatus() ?? .unknown
        }, modelSample: { [weak services] in
            services?.modelProcessSample() ?? .unknown
        })
        window.makeKeyAndOrderFront(nil)
        onPanelsChanged?()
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
        services.runningContextTokens = nil
        services.runningContextModelName = nil
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        localMouseMonitor = nil
        globalMouseMonitor = nil
        metrics = nil
        panel?.close()
        panel = nil
        hud?.close()
        hud = nil
        landing?.cancel(); landing = nil
        ghost?.close(); ghost = nil
        dragStart = nil; dragFrame = nil; nearSlot = false
        chatWindowState.detached = false
        chatWindowState.expanded = false
        onPanelsChanged?()
    }

    @objc private func reposition() {
        guard panel != nil else { return }
        landing?.cancel(); landing = nil
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        guard let screen = index.map({ screens[$0] }) ?? mascot.screen ?? NSScreen.main else { return }
        placePanels(area: screen.visibleFrame)
    }

    private func placePanels(area: CGRect, animate: Bool = false) {
        guard let panel, let hud else { return }
        let size = ChatAttachmentPolicy.attachedSize
        let frames = PanelPlacement.frames(mascot: mascot.frame, area: area, preferredLeft: preferredChatLeft, chatSize: size)
        preferredChatLeft = frames.chatLeft
        if !chatWindowState.detached { setFrame(panel, to: frames.chat, animate: animate) }
        hud.setFrame(frames.hud, display: true)
        onPanelsChanged?()
    }

    @objc private func screenChanged() {
        reposition()
        guard chatWindowState.detached, let panel else { return }
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: panel.frame, screens: screens.map(\.frame))
        if let screen = index.map({ screens[$0] }) ?? NSScreen.main {
            panel.setFrame(ChatAttachmentPolicy.clamped(panel.frame, to: screen.visibleFrame), display: true)
        }
    }

    private func toggleHUD() {
        guard let hud, let metrics else { return }
        if hud.isVisible { hud.orderOut(nil); metrics.stop(); services.runningContextTokens = nil; services.runningContextModelName = nil }
        else {
            hud.orderFront(nil)
            metrics.start(energySaving: services.settings?.energy.enabled ?? true, status: { [weak services] in
                await services?.modelStatus() ?? .unknown
            }, modelSample: { [weak services] in
                services?.modelProcessSample() ?? .unknown
            })
        }
        onPanelsChanged?()
    }

    private func toggleAttachment() {
        if chatWindowState.detached { attach() }
        else { detachAndExpand() }
    }

    private func detachAndExpand() {
        guard let panel else { return }
        chatWindowState.detached = true
        chatWindowState.expanded = true
        let area = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        setFrame(panel, to: ChatAttachmentPolicy.expandedFrame(from: panel.frame, area: area), animate: true)
    }

    private func toggleExpansion() {
        guard let panel else { return }
        guard chatWindowState.detached else { detachAndExpand(); return }
        chatWindowState.expanded.toggle()
        let size = chatWindowState.expanded ? ChatAttachmentPolicy.detachedSize : ChatAttachmentPolicy.attachedSize
        let candidate = CGRect(x: panel.frame.minX, y: panel.frame.maxY - size.height, width: size.width, height: size.height)
        let area = (panel.screen ?? NSScreen.main)?.visibleFrame ?? candidate
        setFrame(panel, to: ChatAttachmentPolicy.clamped(candidate, to: area), animate: true)
    }

    private func setFrame(_ panel: NSPanel, to frame: CGRect, animate: Bool) {
        guard animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(frame, display: true); return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().setFrame(frame, display: true)
        }
    }

    private func handleDrag(_ phase: ChatDragPhase, point: CGPoint) {
        guard let panel else { return }
        switch phase {
        case .began:
            landing?.cancel(); landing = nil
            dragStart = point; dragFrame = panel.frame
        case .changed:
            guard var start = dragStart, var original = dragFrame else { return }
            if !chatWindowState.detached {
                guard ChatAttachmentPolicy.shouldDetach(from: start, to: point) else { return }
                chatWindowState.detached = true
                chatWindowState.expanded = true
                let area = (NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? panel.screen ?? NSScreen.main)?.visibleFrame
                    ?? panel.frame
                original = ChatAttachmentPolicy.detachedDragFrame(from: original, start: start, point: point, area: area)
                panel.setFrame(original, display: true)
                dragFrame = original
                dragStart = point
                start = point
            }
            let proposed = original.offsetBy(dx: point.x - start.x, dy: point.y - start.y)
            let frame = proposed
            panel.setFrame(frame, display: true)
            onPanelsChanged?()
            if let slot = attachmentFrame() {
                let wasNear = nearSlot
                nearSlot = ChatAttachmentPolicy.isNearSlot(point, slot: slot, alreadyNear: wasNear)
                if nearSlot {
                    showGhost(at: slot)
                    if !wasNear { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                } else { hideGhost() }
            } else {
                hideGhost()
            }
        case .ended:
            dragStart = nil; dragFrame = nil
            let canAttach = attachmentFrame().map { ChatAttachmentPolicy.isNearSlot(point, slot: $0, alreadyNear: nearSlot) } ?? false
            if nearSlot && canAttach { attach() } else {
                hideGhost()
                let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? panel.screen ?? NSScreen.main
                if let screen { panel.setFrame(ChatAttachmentPolicy.clamped(panel.frame, to: screen.visibleFrame), display: true) }
            }
            nearSlot = false
        }
    }

    private func attachmentFrame() -> CGRect? {
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        guard let screen = index.map({ screens[$0] }) ?? mascot.screen ?? NSScreen.main else { return nil }
        return PanelPlacement.frames(mascot: mascot.frame, area: screen.visibleFrame,
                                     preferredLeft: preferredChatLeft,
                                     chatSize: ChatAttachmentPolicy.attachedSize).chat
    }

    private func showGhost(at frame: CGRect) {
        if ghost == nil {
            let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
            window.ignoresMouseEvents = true; window.level = .floating
            window.collectionBehavior = mascot.collectionBehavior
            let color = InterfaceTheme(palette: services.characterPalette).primary
            window.contentView = NSHostingView(rootView: AttachmentGhost(color: color))
            ghost = window
        }
        ghost?.setFrame(frame, display: true)
        ghost?.orderFrontRegardless()
    }

    private func hideGhost() { ghost?.close(); ghost = nil }

    private func attach() {
        guard let panel, let target = attachmentFrame() else { hideGhost(); return }
        hideGhost()
        landing?.cancel()
        chatWindowState.expanded = false
        chatWindowState.detached = false
        let start = panel.frame
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(target, display: true)
            return
        }
        landing = Task { @MainActor [weak self, weak panel] in
            for step in 1...12 {
                guard !Task.isCancelled, let panel else { return }
                let progress = Double(step) / 12
                let factor = 1 - exp(-7 * progress) * cos(10 * progress)
                let frame = CGRect(x: start.minX + (target.minX - start.minX) * factor,
                                   y: start.minY + (target.minY - start.minY) * factor,
                                   width: start.width + (target.width - start.width) * factor,
                                   height: start.height + (target.height - start.height) * factor)
                panel.setFrame(frame, display: true)
                try? await Task.sleep(for: .milliseconds(15))
            }
            guard !Task.isCancelled else { return }
            panel?.setFrame(target, display: true)
            self?.landing = nil
        }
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

private struct AttachmentGhost: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(color.opacity(0.10))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(color, lineWidth: 2))
            .overlay(alignment: .top) {
                Text("Отпусти, чтобы прикрепить")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Color(red: 0.055, green: 0.07, blue: 0.11), in: RoundedRectangle(cornerRadius: 7))
                    .padding(10)
            }
            .accessibilityHidden(true)
    }
}

private final class MenuPanel: NSPanel {
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }
}
