import Foundation

/// Adds user memory after request construction without changing model or retry policy.
public struct MemoryAwareModel: OllamaStreaming {
    private let underlying: any OllamaStreaming
    private let memory: MemoryService
    private let currentText: String

    public init(underlying: any OllamaStreaming, memory: MemoryService, currentText: String) {
        self.underlying = underlying; self.memory = memory; self.currentText = currentText
    }

    public func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        let request = await addingMemory(to: messages, tools: tools, settings: settings)
        return try await underlying.chat(messages: request, tools: tools, settings: settings)
    }

    public func streamChat(messages: [OllamaMessage], settings: ModelSettings,
                           onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        let request = await addingMemory(to: messages, tools: [], settings: settings)
        return try await underlying.streamChat(messages: request, settings: settings, onDelta: onDelta)
    }

    private func addingMemory(to messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async -> [OllamaMessage] {
        do {
            let snapshot = try await memory.list()
            return try MemoryRequest.add(to: messages, snapshot: snapshot, currentText: currentText, tools: tools,
                                         contextTokens: settings.contextTokens, numPredict: settings.numPredict)
        } catch {
            NSLog("RebeccAI memory unavailable for this request: %@", error.localizedDescription)
            return messages
        }
    }
}
