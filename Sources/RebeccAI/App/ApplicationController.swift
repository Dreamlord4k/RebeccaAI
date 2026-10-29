import AppKit
import RebeccAICore

@MainActor
final class ApplicationController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var control: NSWindow?
    private var mascot: NSPanel?
    private var mascotInteraction: MascotInteraction?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let control = WindowFactory.control()
        control.delegate = self
        self.control = control

        let mascot = WindowFactory.mascot()
        self.mascot = mascot
        if let view = mascot.contentView as? MascotView {
            mascotInteraction = MascotInteraction(panel: mascot, view: view)
        }
        mascot.orderFrontRegardless()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "◈"
        item.button?.toolTip = "RebeccAI"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Открыть центр", action: #selector(openControl), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Вернуть маскота", action: #selector(restoreMascot), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Выход", action: #selector(quit), keyEquivalent: ""))
        for item in menu.items { item.target = self }
        item.menu = menu
        statusItem = item

        openControl()
    }

    @objc private func openControl() {
        guard let control else { return }
        if control.isMiniaturized { control.deminiaturize(nil) }
        control.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func restoreMascot() {
        guard let mascot else { return }
        let area = NSScreen.main?.visibleFrame ?? mascot.frame
        mascot.setFrameOrigin(WindowPlacement.mascotOrigin(in: area, size: mascot.frame.size))
        mascot.orderFrontRegardless()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === control {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        mascotInteraction?.stop()
    }
}
