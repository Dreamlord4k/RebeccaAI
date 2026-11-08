import AppKit
import RebeccAICore
import SwiftUI

@MainActor
final class PhrasePanel: NSObject {
    var onOpen: ((String) -> Void)?
    var onOpenTranslation: (() -> Void)?
    var obstacles: (() -> [CGRect])?

    private var panel: NSPanel?
    private weak var mascot: NSPanel?
    private var model: SpeechBubbleModel?
    private var typingTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var hovered = false
    private var fullPhrase = ""
    private var translationMode = false
    private var panelSize = NSSize(width: 280, height: 64)
    private var canOpen = true

    var isShowingTranslation: Bool { translationMode && panel != nil }
    var isVisible: Bool { panel != nil }

    /// Short character phrases keep the original 7-second bubble.
    func show(_ text: String, beside mascot: NSPanel, palette: CharacterPalette?) {
        guard !isShowingTranslation else { return }
        fullPhrase = text
        canOpen = true
        let visible = String(text.prefix(140)) + (text.count > 140 ? "…" : "")
        present(size: NSSize(width: 280, height: 64), text: "", detail: "",
                busy: false, isTranslation: false, canOpen: true, beside: mascot, palette: palette)
        startTyping(visible)
        startTimer(seconds: 7)
    }

    func showTranslationWaiting(beside mascot: NSPanel, palette: CharacterPalette?) {
        fullPhrase = ""
        canOpen = false
        present(size: NSSize(width: 360, height: 132), text: "Перевожу…",
                detail: "Выделение получено", busy: true, isTranslation: true,
                canOpen: false, beside: mascot, palette: palette)
        startTimer(seconds: 65)
    }

    func showTranslation(_ result: SelectionTranslation, beside mascot: NSPanel, palette: CharacterPalette?) {
        canOpen = true
        let visible = SelectionBubbleFormat.preview(result.text)
        let detail = SelectionBubbleFormat.detail(for: result)
        if panel != nil, translationMode {
            model?.text = visible
            model?.detail = detail
            model?.busy = false
            model?.canOpen = true
            reposition()
        } else {
            present(size: NSSize(width: 360, height: 132), text: visible, detail: detail,
                    busy: false, isTranslation: true, canOpen: true, beside: mascot, palette: palette)
        }
        let seconds = SelectionBubbleFormat.timerSeconds(for: result.text)
        startTimer(seconds: testSeconds(seconds))
    }

    func showTranslationError(_ message: String, beside mascot: NSPanel, palette: CharacterPalette?) {
        canOpen = false
        if panel != nil, translationMode {
            model?.text = message
            model?.detail = "Клик — закрыть"
            model?.busy = false
            model?.canOpen = false
            reposition()
        } else {
            present(size: NSSize(width: 360, height: 132), text: message,
                    detail: "Клик — закрыть", busy: false, isTranslation: true,
                    canOpen: false, beside: mascot, palette: palette)
        }
        startTimer(seconds: testSeconds(8))
    }

    /// Test-only override; production uses the length-derived timer.
    private func testSeconds(_ value: Double) -> Double {
        if let raw = ProcessInfo.processInfo.environment["REBECCAI_BUBBLE_SECONDS"],
           let seconds = Double(raw), seconds > 0 {
            return seconds
        }
        return value
    }

    func dismissTranslation() {
        if translationMode { dismiss() }
    }

    private func present(size: NSSize, text: String, detail: String, busy: Bool,
                         isTranslation: Bool, canOpen: Bool, beside mascot: NSPanel,
                         palette: CharacterPalette?) {
        dismiss()
        self.canOpen = canOpen
        translationMode = isTranslation
        panelSize = size
        self.mascot = mascot
        let bubble = SpeechBubbleModel()
        bubble.text = text
        bubble.detail = detail
        bubble.busy = busy
        bubble.isTranslation = isTranslation
        bubble.canOpen = canOpen
        model = bubble
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        window.collectionBehavior = mascot.collectionBehavior
        window.contentView = NSHostingView(rootView: SpeechBubbleView(
            model: bubble,
            theme: InterfaceTheme(palette: palette),
            open: { [weak self] in self?.openBubble() }
        ))
        panel = window
        NotificationCenter.default.addObserver(self, selector: #selector(windowChanged(_:)),
                                               name: NSWindow.didMoveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowChanged(_:)),
                                               name: NSWindow.didResizeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reposition),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.updateHover()
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.updateHover()
        }
        reposition()
        updateHover()
        window.orderFrontRegardless()
    }

    private func openBubble() {
        guard canOpen else { dismiss(); return }
        if translationMode { onOpenTranslation?() } else { onOpen?(fullPhrase) }
        dismiss()
    }

    private func startTyping(_ visible: String) {
        typingTask?.cancel()
        typingTask = Task { [weak self] in
            guard let bubble = self?.model else { return }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                bubble.text = visible
            } else {
                for character in visible {
                    guard !Task.isCancelled else { return }
                    bubble.text.append(character)
                    try? await Task.sleep(for: .milliseconds(30))
                }
            }
        }
    }

    private func startTimer(seconds: Double) {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            var timer = SpeechBubbleTimer(seconds: seconds)
            var previous = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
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
                                                avoiding: obstacles?() ?? [], size: panelSize)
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
        typingTask?.cancel(); typingTask = nil
        timerTask?.cancel(); timerTask = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil; globalMonitor = nil
        NotificationCenter.default.removeObserver(self)
        panel?.orderOut(nil); panel = nil
        mascot = nil; model = nil; hovered = false
        translationMode = false
        canOpen = false
    }
}

@MainActor
private final class SpeechBubbleModel: ObservableObject {
    @Published var text = ""
    @Published var detail = ""
    @Published var busy = false
    @Published var isTranslation = false
    @Published var canOpen = true
}

private struct SpeechBubbleView: View {
    @ObservedObject var model: SpeechBubbleModel
    let theme: InterfaceTheme
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Group {
                if model.isTranslation {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text("Перевод")
                                .font(InterfaceTypography.shared.body(11))
                                .foregroundStyle(theme.primary)
                            if model.busy {
                                ProgressView().controlSize(.small).tint(theme.primary)
                            }
                            Spacer(minLength: 0)
                        }
                        Text(model.text.isEmpty ? " " : model.text)
                            .font(InterfaceTypography.shared.body(14))
                            .foregroundStyle(.white)
                            .lineLimit(5)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !model.detail.isEmpty {
                            Text(model.detail)
                                .font(InterfaceTypography.shared.body(11))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    .padding(12)
                } else {
                    Text(model.text.isEmpty ? " " : model.text)
                        .font(InterfaceTypography.shared.body(14))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(theme.background, in: CutCornerShape())
            .overlay(CutCornerShape().stroke(theme.primary.opacity(0.7), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        guard model.isTranslation else { return "Открыть реплику в чате" }
        let content = String(model.text.prefix(240))
        return "Перевод: \(content). \(model.detail)"
    }
}
