import AppKit
import RebeccAICore

@MainActor
final class PhrasePanel {
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    func show(_ text: String, beside mascot: NSPanel) {
        dismiss()
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        let screen = index.map { screens[$0] } ?? mascot.screen ?? NSScreen.main
        guard let screen else { return }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 82),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.ignoresMouseEvents = true
        window.collectionBehavior = mascot.collectionBehavior
        let background = NSVisualEffectView(frame: window.contentRect(forFrameRect: window.frame))
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 13)
        label.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -12),
            label.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            label.heightAnchor.constraint(lessThanOrEqualTo: background.heightAnchor, constant: -12),
        ])
        window.contentView = background
        window.setFrame(MenuPlacement.frame(mascot: mascot.frame, area: screen.visibleFrame, size: window.frame.size), display: false)
        panel = window
        window.orderFrontRegardless()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel(); dismissTask = nil
        panel?.orderOut(nil); panel = nil
    }
}
