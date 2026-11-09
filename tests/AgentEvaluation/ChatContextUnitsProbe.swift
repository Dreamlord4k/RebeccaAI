import Foundation
import RebeccAICore

private struct ProbeOutput: Codable {
    struct Conversion: Codable {
        let prompt_roles: [String]
        let prompt_has_number: Bool
        let prompt_has_tool: Bool
        let prompt_has_tool_calls: Bool
        let prompt: String
        let reply: String
        let error: String?
    }
    struct Translation: Codable {
        let reply: String
        let error: String?
    }
    let model: String
    let conversion: Conversion
    let translation: Translation
    let conversion_ms: Int
    let translation_ms: Int
}

@main
struct ChatContextUnitsProbe {
    static func main() async throws {
        guard CommandLine.arguments.count >= 3 else { throw ConversationError.invalidTurn }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let modelName = CommandLine.arguments[2]
        let output = CommandLine.arguments.count > 3 ? URL(fileURLWithPath: CommandLine.arguments[3]) : nil

        let client = OllamaClient(trustedTransport: LocalOllamaTransport())
        let resolver = ModelCapabilityResolver(provider: client, ttl: 300)
        var settings = ModelSettings()
        settings.name = modelName
        settings.contextTokens = 8192
        settings.numPredictChat = 512
        settings.numPredict = 512
        settings.chatTemperature = 0.7
        settings.temperature = 0.7
        settings.topP = 0.95
        settings.topK = modelName.lowercased().contains("gemma") ? 64 : 20
        settings.thinkingMode = .never
        settings.think = false
        settings.capabilities = await resolver.capabilities(for: modelName)

        let pack = try? CharacterPackLoader.load(root: root.appendingPathComponent("characters"), id: "rebecca")
        let system = ConversationPrompt.chat(
            speechStyle: pack?.manifest.speechStyle,
            identity: pack?.manifest.identity,
            userName: nil,
            guidance: pack?.manifest.conversationGuidance
        )

        var history = ConversationHistory()
        try history.append([
            OllamaMessage(role: "user", content: "Сколько сейчас свободно оперативной памяти?"),
            OllamaMessage(role: "assistant", content: "", toolCalls: [
                .init(function: .init(name: "system_stats", arguments: [:]))
            ]),
            OllamaMessage(role: "tool", content: "{\"memory_available_bytes\":1646182400}", toolName: "system_stats"),
            OllamaMessage(role: "assistant", content: "Свободно 1646182400 байт."),
        ])
        let conversionCurrent = [OllamaMessage(role: "user", content: "переведи в гигабайты")]
        let conversionMessages = try history.requestMessages(
            system: system, current: conversionCurrent, tools: [], contextTokens: 8192,
            conversationOnly: true, numPredict: 512
        )
        let conversionStarted = Date()
        var conversionReply = ""
        var conversionError: String?
        do {
            conversionReply = try await client.chat(messages: conversionMessages, tools: [], settings: settings).content
        } catch {
            conversionError = error.localizedDescription
        }
        let conversionMs = Int(Date().timeIntervalSince(conversionStarted) * 1000)

        let translationCurrent = [OllamaMessage(role: "user", content: "переведи слово serendipity на русский")]
        let translationMessages = try ConversationHistory().requestMessages(
            system: system, current: translationCurrent, tools: [], contextTokens: 8192,
            conversationOnly: true, numPredict: 512
        )
        let translationStarted = Date()
        var translationReply = ""
        var translationError: String?
        do {
            translationReply = try await client.chat(messages: translationMessages, tools: [], settings: settings).content
        } catch {
            translationError = error.localizedDescription
        }
        let translationMs = Int(Date().timeIntervalSince(translationStarted) * 1000)

        let result = ProbeOutput(
            model: modelName,
            conversion: .init(
                prompt_roles: conversionMessages.map(\.role),
                prompt_has_number: conversionMessages.contains { $0.content.contains("1646182400") },
                prompt_has_tool: conversionMessages.contains { $0.role == "tool" },
                prompt_has_tool_calls: conversionMessages.contains { $0.toolCalls?.isEmpty == false },
                prompt: conversionMessages.map { "\($0.role): \($0.content)" }.joined(separator: "\n---\n"),
                reply: conversionReply,
                error: conversionError
            ),
            translation: .init(reply: translationReply, error: translationError),
            conversion_ms: conversionMs,
            translation_ms: translationMs
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(result)
        if let output {
            try data.write(to: output, options: .atomic)
        } else {
            print(String(decoding: data, as: UTF8.self))
        }
    }
}
