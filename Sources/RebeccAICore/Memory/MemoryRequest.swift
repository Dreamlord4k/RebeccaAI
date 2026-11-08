import Foundation

public enum MemoryRequest {
    /// Adds complete records only when the fully serialized request stays in budget.
    public static func add(to messages: [OllamaMessage], snapshot: MemorySnapshot,
                           currentText: String, tools: [ToolValue], contextTokens: Int,
                           numPredict: Int) throws -> [OllamaMessage] {
        guard let index = messages.firstIndex(where: { $0.role == "system" }) else { return messages }
        let allowed = contextTokens - max(0, min(numPredict, contextTokens))
        guard allowed > 0 else { return messages }
        var maxBytes = MemoryPrompt.maximumBytes
        while maxBytes > 0 {
            guard let block = MemoryPrompt.block(snapshot: snapshot, userText: currentText, maxBytes: maxBytes) else { return messages }
            var result = messages
            let base = messages[index]
            result[index] = OllamaMessage(role: base.role, content: base.content + block,
                                          toolCalls: base.toolCalls, toolName: base.toolName,
                                          toolCallID: base.toolCallID, images: base.images,
                                          telemetry: base.telemetry, truncated: base.truncated,
                                          hasAttachments: base.hasAttachments,
                                          attachmentTokenCost: base.attachmentTokenCost)
            if try ConversationHistory.estimateRequestTokens(messages: result, tools: tools) <= allowed { return result }
            maxBytes = block.utf8.count - 1
        }
        return messages
    }
}
