import AppKit
import RebeccAICore
import SwiftUI

@MainActor
enum WindowFactory {
    static func control(model: SettingsViewModel, tools: ToolServices, chat: ChatViewModel, navigation:ControlNavigation? = nil) -> NSWindow {
        let navigation=navigation ?? ControlNavigation()
        return RedesignControlWindow.make(model:model,tools:tools,chat:chat,navigation:navigation)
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
