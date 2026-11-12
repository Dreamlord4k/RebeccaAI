import AppKit
import RebeccAICore
import SwiftUI

enum SpeechBubbleAction: String, Equatable {
    case done, snooze, dismiss, openChat, acknowledge

    var title: String {
        switch self {
        case .done: "Готово"
        case .snooze: "Отложить"
        case .dismiss: "Свернуть"
        case .openChat: "В чат"
        case .acknowledge: "✓"
        }
    }
}

struct SpeechBubbleContent {
    var title = ""
    var text = ""
    var detail = ""
    var busy = false
    var canOpen = true
    var dismissOnOpen = true
    var isTranslation = false
    var actions: [SpeechBubbleAction] = []
    var autoDismissSeconds: Double? = 7
    var typing = false
    var size = NSSize(width: 280, height: 64)
}

@MainActor
final class PhrasePanel: NSObject {
    var onOpen: ((String) -> Void)?
    var onOpenTranslation: (() -> Void)?
    var onDismiss: (() -> Void)?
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
    private var dismissOnOpen = true
    private var actionHandler: ((SpeechBubbleAction) -> Void)?

    var isShowingTranslation: Bool { translationMode && panel != nil }
    var isVisible: Bool { panel != nil }

    /// Short character phrases keep the original 7-second bubble.
    func show(_ text: String, beside mascot: NSPanel, palette: CharacterPalette?) {
        show(content: SpeechBubbleContent(text: text, typing: true, size: NSSize(width: 280, height: 64)),
             beside: mascot, palette: palette)
    }

    func showTranslationWaiting(beside mascot: NSPanel, palette: CharacterPalette?) {
        show(content: SpeechBubbleContent(
            title: "Перевод", text: "Перевожу…", detail: "Выделение получено",
            busy: true, canOpen: false, isTranslation: true,
            autoDismissSeconds: 65, size: NSSize(width: 360, height: 132)
        ), beside: mascot, palette: palette)
    }

    func showTranslation(_ result: SelectionTranslation, beside mascot: NSPanel, palette: CharacterPalette?) {
        let visible = SelectionBubbleFormat.preview(result.text)
        let content = SpeechBubbleContent(
            title: "Перевод", text: visible, detail: SelectionBubbleFormat.detail(for: result),
            isTranslation: true, autoDismissSeconds: testSeconds(SelectionBubbleFormat.timerSeconds(for: result.text)),
            size: NSSize(width: 360, height: 132)
        )
        show(content: content, beside: mascot, palette: palette)
    }

    func showTranslationError(_ message: String, beside mascot: NSPanel, palette: CharacterPalette?) {
        show(content: SpeechBubbleContent(
            title: "Перевод", text: message, detail: "Клик — закрыть", canOpen: false,
            isTranslation: true, autoDismissSeconds: testSeconds(8),
            size: NSSize(width: 360, height: 132)
        ), beside: mascot, palette: palette)
    }

    func show(content: SpeechBubbleContent, beside mascot: NSPanel, palette: CharacterPalette?,
              onAction: ((SpeechBubbleAction) -> Void)? = nil) {
        fullPhrase = content.text
        if panel != nil, translationMode, content.isTranslation {
            update(content)
        } else {
            present(content: content, beside: mascot, palette: palette)
        }
        actionHandler = onAction
        if content.typing {
            startTyping(content.text)
        } else {
            typingTask?.cancel(); typingTask = nil
            model?.text = content.text
        }
        if let seconds = content.autoDismissSeconds {
            startTimer(seconds: seconds)
        } else {
            timerTask?.cancel(); timerTask = nil
        }
    }

    private func update(_ content: SpeechBubbleContent) {
        canOpen = content.canOpen
        dismissOnOpen = content.dismissOnOpen
        panelSize = content.size
        model?.title = content.title
        model?.text = content.text
        model?.detail = content.detail
        model?.busy = content.busy
        model?.canOpen = content.canOpen
        model?.actions = content.actions
        if let panel {
            panel.setContentSize(content.size)
        }
        reposition()
        updateHover()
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

    private func present(content: SpeechBubbleContent, beside mascot: NSPanel,
                         palette: CharacterPalette?) {
        dismiss(notify: false)
        self.canOpen = content.canOpen
        dismissOnOpen = content.dismissOnOpen
        translationMode = content.isTranslation
        panelSize = content.size
        self.mascot = mascot
        let bubble = SpeechBubbleModel()
        bubble.title = content.title
        bubble.text = content.text
        bubble.detail = content.detail
        bubble.busy = content.busy
        bubble.isTranslation = content.isTranslation
        bubble.canOpen = content.canOpen
        bubble.actions = content.actions
        model = bubble
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: content.size),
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
            open: { [weak self] in self?.openBubble() },
            action: { [weak self] action in self?.actionHandler?(action) }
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
        guard canOpen else { return }
        if translationMode { onOpenTranslation?() } else { onOpen?(fullPhrase) }
        if dismissOnOpen { dismiss() }
    }

    private func startTyping(_ visible: String) {
        typingTask?.cancel()
        typingTask = Task { [weak self] in
            guard let bubble = self?.model else { return }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                bubble.text = visible
            } else {
                bubble.text = ""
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

    func dismiss(notify: Bool = true) {
        let wasVisible = panel != nil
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
        dismissOnOpen = true
        actionHandler = nil
        if wasVisible && notify { onDismiss?() }
    }
}

@MainActor
private final class SpeechBubbleModel: ObservableObject {
    @Published var title = ""
    @Published var text = ""
    @Published var detail = ""
    @Published var busy = false
    @Published var isTranslation = false
    @Published var canOpen = true
    @Published var actions: [SpeechBubbleAction] = []
}

private struct SpeechBubbleView: View {
    @ObservedObject var model: SpeechBubbleModel
    let theme: InterfaceTheme
    let open: () -> Void
    let action: (SpeechBubbleAction) -> Void

    var body: some View {
        Group {
            if model.actions.isEmpty {
                Button(action: open) { content }
                    .buttonStyle(.plain)
                    .accessibilityLabel(accessibilityLabel)
            } else {
                content
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !model.title.isEmpty {
                HStack(spacing: 6) {
                    Text(model.title)
                        .font(InterfaceTypography.shared.body(11))
                        .foregroundStyle(theme.primary)
                    if model.busy { ProgressView().controlSize(.small).tint(theme.primary) }
                    Spacer(minLength: 0)
                }
            }
            Text(model.text.isEmpty ? " " : model.text)
                .font(InterfaceTypography.shared.body(14))
                .foregroundStyle(.white)
                .lineLimit(model.isTranslation ? 5 : 4)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { if model.canOpen { open() } }
            if !model.detail.isEmpty {
                Text(model.detail)
                    .font(InterfaceTypography.shared.body(11))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(2)
                    .contentShape(Rectangle())
                    .onTapGesture { if model.canOpen { open() } }
            }
            if !model.actions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(model.actions, id: \.rawValue) { item in
                        Button(item.title) { action(item) }
                            .buttonStyle(.plain)
                            .font(InterfaceTypography.shared.body(12, weight: 500))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(theme.primary.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.primary.opacity(0.45), lineWidth: 1))
                            .accessibilityLabel(item.title)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(theme.background, in: CutCornerShape())
        .overlay(CutCornerShape().stroke(theme.primary.opacity(0.7), lineWidth: 1))
    }

    private var accessibilityLabel: String {
        if model.isTranslation {
            let content = String(model.text.prefix(240))
            return "Перевод: \(content). \(model.detail)"
        }
        return "Открыть реплику в чате"
    }
}
