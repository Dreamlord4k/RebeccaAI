import AppKit
import RebeccAICore
import SwiftUI

/// Presentation adapter for the one BubbleQueue. It owns no reminder policy:
/// actions are forwarded to the shared service by ApplicationController.
@MainActor
final class BubblePresenter {
    var onOpenPhrase: ((String) -> Void)?
    var onOpenFact: ((BubbleEvent) -> Void)?
    var onOpenTranslation: (() -> Void)?
    var onOpenChat: (() -> Void)?
    var onOpenTask: ((String) -> Void)?
    var onReminderAction: (@MainActor (BubbleEvent, BubbleAction) async throws -> Void)?
    var onReminderAcknowledge: (@MainActor (BubbleEvent) async -> Void)?
    var onReminderPresented: (@MainActor (BubbleEvent) async -> Void)?
    var onFactPresented: (@MainActor (BubbleEvent) -> Void)?
    var obstacles: (() -> [CGRect])? {
        didSet { panel.obstacles = obstacles }
    }

    private let panel = PhrasePanel()
    private let badge = CompactBubblePanel()
    private var queue = BubbleQueue()
    private var current: BubbleEvent?
    private var collapsed = Set<String>()
    private weak var mascot: NSPanel?
    private var palette: CharacterPalette?
    private var quiet = false
    private var actionTask: Task<Void, Never>?

    var isShowingTranslation: Bool {
        current?.kind == .translation && panel.isShowingTranslation
    }

    var pendingReminderCount: Int { queue.reminderCount }
    var hasReminderActivity: Bool { queue.reminderCount > 0 || current?.kind == .reminder }
    var currentEventID: String? { current?.id }

    init() {
        panel.onOpen = { [weak self] text in self?.openCurrent(text) }
        panel.onOpenTranslation = { [weak self] in self?.onOpenTranslation?() }
        panel.onDismiss = { [weak self] in self?.panelDismissed() }
    }

    func bind(mascot: NSPanel, palette: CharacterPalette?) {
        self.mascot = mascot
        self.palette = palette
        panel.obstacles = obstacles
        if let current {
            show(current)
        } else {
            presentNext()
        }
    }

    func setPalette(_ palette: CharacterPalette?,markRoot:URL? = nil) {
        panel.markRoot=markRoot
        self.palette = palette
    }

    func showIdle(_ text: String) {
        guard !quiet else { return }
        enqueue(BubbleEvent(id: "idle:\(UUID().uuidString)", kind: .idle, text: text,
                            autoDismissSeconds: 7))
    }

    @discardableResult
    func showFact(_ fact: AmbientFact, text: String) -> Bool {
        enqueue(BubbleEvent(id: "fact:\(fact.id)", kind: .fact, title: "Факт",
                            text: text, detail: AmbientFactPresentation.bubbleDetail(fact),
                            contextID: fact.id, autoDismissSeconds: 15))
    }

    func showTranslationWaiting() {
        enqueue(translationEvent(text: "Перевожу…", detail: "Выделение получено",
                                 busy: true, canOpen: false, seconds: 65))
    }

    func showTranslation(_ result: SelectionTranslation) {
        enqueue(translationEvent(text: SelectionBubbleFormat.preview(result.text),
                                 detail: SelectionBubbleFormat.detail(for: result),
                                 busy: false, canOpen: true,
                                 seconds: SelectionBubbleFormat.timerSeconds(for: result.text)))
    }

    func showTranslationError(_ message: String) {
        enqueue(translationEvent(text: message, detail: "Клик — закрыть",
                                 busy: false, canOpen: false, seconds: 8))
    }

    func dismissTranslation() {
        guard current?.kind == .translation else { return }
        let id = current?.id
        panel.dismiss(notify: false)
        current = nil
        if let id { queue.acknowledge(id) }
        presentNext()
    }

    func setQuiet(_ active: Bool) {
        quiet = active
        if active {
            queue.removeAll(kinds: [.idle, .fact])
            if let kind = current?.kind, kind == .idle || kind == .fact {
                panel.dismiss(notify: false)
                if let id = current?.id { queue.acknowledge(id) }
                current = nil
                presentNext()
            }
        }
        updateBadge()
    }

    func reposition() {
        panel.reposition()
        badge.reposition()
    }

    func dismissAll() {
        actionTask?.cancel(); actionTask = nil
        panel.dismiss(notify: false)
        current = nil
        queue = BubbleQueue()
        collapsed.removeAll()
        badge.dismiss()
    }

    // MARK: - Queue

    private func translationEvent(text: String, detail: String, busy: Bool,
                                  canOpen: Bool, seconds: Double) -> BubbleEvent {
        BubbleEvent(id: "translation", kind: .translation, title: "Перевод", text: text,
                    detail: detail, busy: busy, canOpen: canOpen,
                    autoDismissSeconds: seconds)
    }

    @discardableResult
    func enqueue(_ event: BubbleEvent) -> Bool {
        if (event.kind == .idle || event.kind == .fact), quiet { return false }
        queue.enqueue(event)
        if current?.id == event.id {
            current = event
            show(event)
            return true
        }
        if current == nil {
            presentNext()
        } else if let current, event.priority > current.priority {
            panel.dismiss(notify: false)
            self.current = nil
            presentNext()
        } else {
            updateBadge()
        }
        return true
    }

    private func presentNext() {
        guard current == nil else { return }
        let candidate = queue.pending.first { !collapsed.contains($0.id) }
        guard let event = candidate else {
            updateBadge()
            return
        }
        current = event
        badge.dismiss()
        show(event)
    }

    private func show(_ event: BubbleEvent) {
        var content = SpeechBubbleContent()
        content.title = event.title
        content.text = event.text
        content.detail = event.detail
        content.busy = event.busy
        content.canOpen = event.canOpen
        content.dismissOnOpen = event.kind != .reminder
        content.isTranslation = event.kind == .translation
        content.actions = orderedActions(event.actions)
        content.autoDismissSeconds = event.autoDismissSeconds
        content.typing = event.kind == .idle
        content.size = size(for: event)
        guard let mascot else { return }
        panel.show(content: content, beside: mascot, palette: palette) { [weak self] action in
            self?.handle(action)
        }
        if event.kind == .reminder {
            Task { [weak self] in await self?.onReminderPresented?(event) }
        } else if event.kind == .fact {
            onFactPresented?(event)
        }
    }

    private func size(for event: BubbleEvent) -> NSSize {
        switch event.kind {
        case .translation, .error: NSSize(width: 360, height: 132)
        case .reminder: NSSize(width: 320, height: 112)
        case .requestedResult, .activeOperation: NSSize(width: 360, height: 132)
        case .fact: NSSize(width: 300, height: 92)
        case .idle: NSSize(width: 280, height: 64)
        }
    }

    private func orderedActions(_ actions: Set<BubbleAction>) -> [SpeechBubbleAction] {
        [BubbleAction.done, .snooze, .openChat, .dismiss, .acknowledge].compactMap { action in
            guard actions.contains(action) else { return nil }
            return SpeechBubbleAction(rawValue: action.rawValue)
        }
    }

    private func panelDismissed() {
        guard let event = current else { return }
        // D1 reminders and task notices have no completion action and leave no
        // collapsed badge. Their delivery state is recorded by the app callback.
        queue.acknowledge(event.id)
        current = nil
        presentNext()
    }

    private func handle(_ action: SpeechBubbleAction) {
        guard let event = current else { return }
        switch action {
        case .acknowledge:
            guard let callback = onReminderAcknowledge else { return }
            actionTask?.cancel()
            actionTask = Task { [weak self] in
                guard let self else { return }
                await callback(event)
                queue.acknowledge(event.id)
                panel.dismiss(notify: false)
                current = nil
                presentNext()
            }
        case .done, .snooze:
            guard let callback = onReminderAction else { return }
            actionTask?.cancel()
            actionTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let coreAction: BubbleAction = action == .done ? .done : .snooze
                    try await callback(event, coreAction)
                    queue.acknowledge(event.id)
                    panel.dismiss(notify: false)
                    current = nil
                    presentNext()
                } catch {
                    let updated = BubbleEvent(id: event.id, kind: event.kind, title: event.title,
                                          text: event.text, detail: error.localizedDescription,
                                          busy: false, canOpen: false, actions: event.actions,
                                          groupKey: event.groupKey, contextID: event.contextID,
                                          revision: event.revision, createdAt: event.createdAt,
                                          autoDismissSeconds: nil)
                    queue.enqueue(updated)
                    current = updated
                    show(updated)
                }
            }
        case .dismiss, .openChat:
            if action == .openChat { onOpenChat?() }
            collapsed.insert(event.id)
            panel.dismiss(notify: false)
            current = nil
            updateBadge()
        }
    }

    private func openCurrent(_ text: String) {
        guard let event = current else { return }
        if event.groupKey == "tasks", let date = event.contextID {
            onOpenTask?(date)
            return
        }
        switch event.kind {
        case .translation: onOpenTranslation?()
        case .reminder: onOpenChat?()
        case .fact: onOpenFact?(event)
        default: onOpenPhrase?(text)
        }
    }

    private func updateBadge() {
        guard !collapsed.isEmpty, let mascot else {
            badge.dismiss()
            return
        }
        badge.show(count: collapsed.count, mascot: mascot, palette: palette) { [weak self] in
            self?.expandNextCollapsed()
        }
    }

    private func expandNextCollapsed() {
        guard current == nil else {
            onOpenChat?()
            return
        }
        guard let event = queue.pending.first(where: { collapsed.contains($0.id) }) else {
            badge.dismiss()
            return
        }
        collapsed.remove(event.id)
        badge.dismiss()
        presentNext()
    }
}

@MainActor
private final class CompactBubblePanel {
    private var panel: NSPanel?
    private weak var mascot: NSPanel?
    private var palette: CharacterPalette?

    func show(count: Int, mascot: NSPanel, palette: CharacterPalette?, open: @escaping () -> Void) {
        dismiss()
        self.mascot = mascot
        self.palette = palette
        let size = NSSize(width: 50, height: 38)
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        window.collectionBehavior = mascot.collectionBehavior
        window.contentView = NSHostingView(rootView: CompactBubbleView(
            count: count, theme: InterfaceTheme(palette: palette), open: open
        ))
        panel = window
        reposition()
        window.orderFrontRegardless()
    }

    func reposition() {
        guard let panel, let mascot else { return }
        let screens = NSScreen.screens
        let index = MenuPlacement.screenIndex(mascot: mascot.frame, screens: screens.map(\.frame))
        guard let screen = index.map({ screens[$0] }) ?? mascot.screen ?? NSScreen.main else { return }
        let frame = SpeechBubblePlacement.frame(mascot: mascot.frame, area: screen.visibleFrame,
                                                avoiding: [], size: panel.frame.size)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
        mascot = nil
    }
}

private struct CompactBubbleView: View {
    let count: Int
    let theme: InterfaceTheme
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 3) {
                Image(systemName: "bell.badge.fill")
                Text("\(count)").monospacedDigit()
            }
            .font(InterfaceTypography.shared.body(12, weight: 600))
            .foregroundStyle(theme.primary)
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(theme.background, in: CutCornerShape())
            .overlay(CutCornerShape().stroke(theme.primary.opacity(0.7), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Напоминания: \(count). Открыть")
    }
}
