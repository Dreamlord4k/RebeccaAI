import AppKit

private final class ClickView: NSView {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

private final class SpikeWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class SpikePanel {
    private var panel: NSPanel?
    private var hideTask: DispatchWorkItem?

    func show(_ report: CaptureReport) {
        hide()
        let width: CGFloat = 420
        let height: CGFloat = 238
        let window = SpikeWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.hidesOnDeactivate = false

        let content = ClickView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(calibratedRed: 0.05, green: 0.12, blue: 0.16, alpha: 0.97).cgColor
        content.layer?.cornerRadius = 14
        content.layer?.borderWidth = 1
        content.layer?.borderColor = NSColor(calibratedRed: 0.56, green: 0.91, blue: 0.95, alpha: 0.55).cgColor
        content.onClick = { [weak self] in self?.hide() }

        let header = NSTextField(labelWithString: "S7 • \(report.source.rawValue) • \(report.appName)")
        header.font = .systemFont(ofSize: 12, weight: .semibold)
        header.textColor = NSColor(calibratedRed: 0.56, green: 0.91, blue: 0.95, alpha: 1)
        header.frame = NSRect(x: 16, y: height - 30, width: width - 32, height: 16)

        let preview: String
        if let text = report.text {
            preview = String(text.prefix(320)) + (text.count > 320 ? "…" : "")
        } else {
            preview = report.summary
        }
        let body = NSTextField(wrappingLabelWithString: preview)
        body.font = .systemFont(ofSize: 13)
        body.textColor = .white
        body.maximumNumberOfLines = 6
        body.lineBreakMode = .byTruncatingTail
        body.frame = NSRect(x: 16, y: 70, width: width - 32, height: 118)

        let detailText = "\(report.summary) • \(report.characterCount) симв. • \(report.durationMS) мс\n\(report.detail)"
        let detail = NSTextField(wrappingLabelWithString: detailText)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = NSColor(white: 0.76, alpha: 1)
        detail.maximumNumberOfLines = 3
        detail.lineBreakMode = .byTruncatingTail
        detail.frame = NSRect(x: 16, y: 14, width: width - 32, height: 46)

        content.addSubview(header)
        content.addSubview(body)
        content.addSubview(detail)
        window.contentView = content

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            var origin = NSPoint(x: mouse.x + 16, y: mouse.y + 16)
            if origin.x + width > visible.maxX { origin.x = visible.maxX - width - 8 }
            if origin.y + height > visible.maxY { origin.y = mouse.y - height - 16 }
            origin.x = max(visible.minX + 8, origin.x)
            origin.y = max(visible.minY + 8, origin.y)
            window.setFrameOrigin(origin)
        }

        panel = window
        window.orderFrontRegardless()

        let task = DispatchWorkItem { [weak self] in self?.hide() }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: task)
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        panel?.orderOut(nil)
        panel = nil
    }
}
