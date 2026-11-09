import Foundation

@main
struct ChatScrollChecks {
    @MainActor
    static func main() {
        let policy = ChatScrollPolicy()
        precondition(policy.followsBottom && !policy.showsNewContent)

        // Reading old messages: new lines are counted, not auto-followed.
        policy.viewportChanged(isAtBottom: false)
        policy.linesChanged(from: 2, to: 5)
        precondition(!policy.followsBottom)
        precondition(policy.unreadLines == 3 && policy.showsNewContent)
        precondition(policy.indicatorTitle == "Новые сообщения: 3")

        // Streaming text keeps the indicator alive without inflating the line count.
        policy.streamChanged(hasText: true)
        precondition(policy.showsNewContent && policy.isStreaming)
        policy.streamChanged(hasText: false)
        precondition(policy.showsNewContent && !policy.isStreaming)

        // Returning to the bottom clears the affordance; new content follows again.
        policy.scrolledToBottom()
        precondition(policy.followsBottom && !policy.showsNewContent)
        policy.linesChanged(from: 5, to: 6)
        precondition(policy.unreadLines == 0 && !policy.showsNewContent)

        // A single unseen line uses the short title.
        policy.viewportChanged(isAtBottom: false)
        policy.linesChanged(from: 6, to: 7)
        precondition(policy.indicatorTitle == "Новый ответ")

        // A new chat and a line reset return to the bottom without a stale indicator.
        policy.resetForNewChat()
        precondition(policy.followsBottom && !policy.showsNewContent)
        policy.viewportChanged(isAtBottom: false)
        policy.linesChanged(from: 9, to: 0)
        precondition(policy.followsBottom && !policy.showsNewContent)

        // Scrolling up before a stream starts still shows the indicator once text arrives.
        policy.viewportChanged(isAtBottom: false)
        policy.streamChanged(hasText: true)
        precondition(policy.showsNewContent && policy.isStreaming)

        print("PASS: chat scroll follows only at the bottom and reports unseen content")
    }
}
