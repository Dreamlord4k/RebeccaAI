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
        let answer: OllamaMessage
        do { answer = try await client.chat(messages: messages, tools: tools, settings: settings) }
        catch OllamaError.timeout {
            FileHandle.standardError.write(Data("Ollama request timed out; retrying once.\n".utf8))
            do { answer = try await client.chat(messages: messages, tools: tools, settings: settings) }
            catch { FileHandle.standardError.write(Data("Ollama retry failed: \(error.localizedDescription)\n".utf8)); throw error }
        }
        if let path = ProcessInfo.processInfo.environment["REBECCAI_MODEL_CHECKPOINT"] {
            if !FileManager.default.fileExists(atPath: path) { _ = FileManager.default.createFile(atPath: path, contents: nil) }
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
            let data = try JSONEncoder().encode(["answer": answer.content])
            try handle.seekToEnd(); try handle.write(contentsOf: data + Data("\n".utf8)); try handle.synchronize(); try handle.close()
        }
        return answer
    }
}
