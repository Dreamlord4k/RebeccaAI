import Foundation
import RebeccAICore

actor RetryModel: OllamaChatting {
    private let client: OllamaClient
    init() throws { client = try OllamaClient() }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        var settings = settings
        settings.requestTimeoutSeconds = 120
        settings.contextTokens = 8192
        settings.idleSeconds = 300
        do { return try await client.chat(messages: messages, tools: tools, settings: settings) }
        catch OllamaError.timeout {
            FileHandle.standardError.write(Data("Ollama request timed out; retrying once.\n".utf8))
            do { return try await client.chat(messages: messages, tools: tools, settings: settings) }
            catch { FileHandle.standardError.write(Data("Ollama retry failed: \(error.localizedDescription)\n".utf8)); throw error }
        }
    }
}
