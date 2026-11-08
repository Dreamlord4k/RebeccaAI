import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class PhrasePanel: NSObject {
    var onOpen: ((String) -> Void)?
    var obstacles: (() -> [CGRect])?
    private var panel: NSPanel?
    private weak var mascot: NSPanel?
    private var model: SpeechBubbleModel?
    private var task: Task<Void, Never>?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var hovered = false

    func show(_ text: String, beside mascot: NSPanel, palette: CharacterPalette?) {
        dismiss()
        self.mascot = mascot
        let bubble = SpeechBubbleModel()
        model = bubble
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 64),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        window.collectionBehavior = mascot.collectionBehavior
        window.contentView = NSHostingView(rootView: SpeechBubbleView(model: bubble, theme: InterfaceTheme(palette: palette)) { [weak self] in
            self?.onOpen?(text)
            self?.dismiss()
        })
        panel = window
        NotificationCenter.default.addObserver(self, selector: #selector(windowChanged(_:)), name: NSWindow.didMoveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowChanged(_:)), name: NSWindow.didResizeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reposition), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.updateHover()
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.updateHover() }
        reposition()
        updateHover()
        window.orderFrontRegardless()
        let visible = String(text.prefix(140)) + (text.count > 140 ? "…" : "")
        task = Task { [weak self, weak bubble] in
            guard let bubble else { return }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                bubble.text = visible
            } else {
                for character in visible {
                    guard !Task.isCancelled else { return }
                    bubble.text.append(character)
                    try? await Task.sleep(for: .milliseconds(30))
                }
            }
            var timer = SpeechBubbleTimer()
            var previous = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if timer.advance(seconds: now - previous, hovered: self.hovered) { break }
                previous = now
            }
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    @objc func reposition() {
        guard let panel, let mascot else { return }
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        guard let screen = index.map({ screens[$0] }) ?? mascot.screen ?? NSScreen.main else { return }
        let frame = SpeechBubblePlacement.frame(mascot: mascot.frame, area: screen.visibleFrame,
                                                avoiding: obstacles?() ?? [])
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        updateHover()
    }

    @objc private func windowChanged(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window !== panel else { return }
        reposition()
    }

    private func updateHover() {
        guard let panel else { return }
        let point = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        hovered = PanelPlacement.containsInteractivePoint(point, size: panel.frame.size, inset: 0)
        panel.ignoresMouseEvents = !hovered
    }

    func dismiss() {
        task?.cancel(); task = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil; globalMonitor = nil
        NotificationCenter.default.removeObserver(self)
        panel?.orderOut(nil); panel = nil
        mascot = nil; model = nil; hovered = false
    }

    /// S7.06 replaces this with the translation bubble lifecycle.
    func dismissTranslation() {}
}

@MainActor
private final class SpeechBubbleModel: ObservableObject {
    @Published var text = ""
}

private struct SpeechBubbleView: View {
    @ObservedObject var model: SpeechBubbleModel
    let theme: InterfaceTheme
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Text(model.text.isEmpty ? " " : model.text)
                .font(InterfaceTypography.shared.body(14)).foregroundStyle(.white).lineLimit(2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .background(theme.background, in: CutCornerShape())
                .overlay(CutCornerShape().stroke(theme.primary.opacity(0.7), lineWidth: 1))
        }.buttonStyle(.plain).accessibilityLabel("Открыть реплику в чате")
    }
}
