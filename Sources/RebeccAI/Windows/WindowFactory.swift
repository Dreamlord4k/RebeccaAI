import AppKit
import RebeccAICore
import SwiftUI

@MainActor
enum WindowFactory {
    static func control(model: SettingsViewModel, tools: ToolServices, chat: ChatViewModel, navigation:ControlNavigation? = nil) -> NSWindow {
        let navigation=navigation ?? ControlNavigation()
        if Redesign.enabled { return RedesignControlWindow.make(model:model,tools:tools,chat:chat,navigation:navigation) }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "RebeccAI — центр управления"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.center()

        let effect = NSVisualEffectView(frame: window.contentView?.bounds ?? .zero)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        let hosting = NSHostingView(rootView: ControlView(model: model, tools: tools, chat: chat,navigation:navigation))
        hosting.frame = effect.bounds
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)
        window.contentView = effect
        return window
    }

    static func mascot(origin: NSPoint? = nil) -> NSPanel {
        let size = NSSize(width: 160, height: 200)
        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = origin ?? WindowPlacement.mascotOrigin(in: area, size: size)
        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "RebeccAI — маскот"
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenNone]
        panel.contentView = MascotView(frame: NSRect(origin: .zero, size: size))
        return panel
    }
}
