import Foundation

extension ToolLoopResult {
    public static func memoryReply(userText: String, reply: String) -> ToolLoopResult {
        ToolLoopResult(reply: reply, turn: [OllamaMessage(role: "user", content: userText), OllamaMessage(role: "assistant", content: reply)])
    }
}
