import Combine
import Foundation

/// Pure chat scroll state. SwiftUI owns the actual `ScrollView`; this type only
/// decides whether to follow the stream or show the "new content" affordance.
@MainActor
final class ChatScrollPolicy: ObservableObject {
    @Published private(set) var followsBottom = true
    @Published private(set) var unreadLines = 0
    @Published private(set) var isStreaming = false
    private(set) var hasOpened = false

    var showsNewContent: Bool {
        !followsBottom && (unreadLines > 0 || isStreaming)
    }

    var indicatorTitle: String {
        if unreadLines > 1 { return "Новые сообщения: \(unreadLines)" }
        if unreadLines == 1 || isStreaming { return "Новый ответ" }
        return ""
    }

    func resetForNewChat() {
        followsBottom = true
        unreadLines = 0
        isStreaming = false
    }

    func markOpened() { hasOpened = true }

    /// Called on every layout/scroll preference update.
    func viewportChanged(isAtBottom: Bool) {
        followsBottom = isAtBottom
        if isAtBottom {
            unreadLines = 0
            isStreaming = false
        }
    }

    func linesChanged(from oldCount: Int, to newCount: Int) {
        guard newCount != oldCount else { return }
        if newCount < oldCount {
            resetForNewChat()
            return
        }
        if !followsBottom { unreadLines += newCount - oldCount }
    }

    func streamChanged(hasText: Bool) {
        if hasText && !followsBottom { isStreaming = true }
        else if !hasText { isStreaming = false }
    }

    func scrolledToBottom() {
        followsBottom = true
        unreadLines = 0
        isStreaming = false
    }
}
