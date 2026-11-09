import Foundation

/// Adds user memory after request construction without changing model or retry policy.
public struct MemoryAwareModel: OllamaStreaming {
    public typealias MemoryUnavailableHandler = @Sendable (String) -> Void
    private let underlying: any OllamaStreaming
    private let memory: any MemorySnapshotProviding
    private let currentText: String
    private let warning: MemoryWarningOnce?

    public init(underlying: any OllamaStreaming, memory: any MemorySnapshotProviding, currentText: String,
                onUnavailable: MemoryUnavailableHandler? = nil) {
        self.underlying = underlying; self.memory = memory; self.currentText = currentText
        self.warning = onUnavailable.map { MemoryWarningOnce(handler: $0) }
    }

    public func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        let request = try await addingMemory(to: messages, tools: tools, settings: settings)
        return try await underlying.chat(messages: request, tools: tools, settings: settings)
    }

    public func streamChat(messages: [OllamaMessage], settings: ModelSettings,
                           onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        let request = try await addingMemory(to: messages, tools: [], settings: settings)
        return try await underlying.streamChat(messages: request, settings: settings, onDelta: onDelta)
    }

    private func addingMemory(to messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> [OllamaMessage] {
        do {
            let snapshot = try await memory.list()
            return try MemoryRequest.add(to: messages, snapshot: snapshot, currentText: currentText, tools: tools,
                                         contextTokens: settings.contextTokens, numPredict: settings.numPredict)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            NSLog("RebeccAI memory unavailable for this request: %@", error.localizedDescription)
            await warning?.report("Память недоступна: \(error.localizedDescription)")
            return messages
        }
    }
}

private actor MemoryWarningOnce {
    private var reported = false
    private let handler: @Sendable (String) -> Void

    init(handler: @escaping @Sendable (String) -> Void) {
        self.handler = handler
    }

    func report(_ message: String) {
        guard !reported else { return }
        reported = true
        handler(message)
    }
}
