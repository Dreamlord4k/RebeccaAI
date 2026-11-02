import Foundation
import RebeccAICore

actor Output {
    private var text = ""
    private var count = 0
    func add(_ delta: String) {
        count += 1
        text += delta
        try? Data(text.utf8).write(to: URL(fileURLWithPath: ".build/u5-live-partial.txt"), options: .atomic)
    }
    func result() -> (String, Int) { (text, count) }
}

@main struct Check {
    static func main() async throws {
        let output = Output()
        let client = try OllamaClient()
        var settings = ModelSettings()
        settings.contextTokens = 2048
        settings.idleSeconds = 30
        let result = try await client.streamChat(messages: [OllamaMessage(role: "user", content: "Напиши три коротких предложения по-русски о погоде.")], settings: settings) {
            await output.add($0)
        }
        let (assembled, count) = await output.result()
        guard count > 1, assembled == result.content, !assembled.isEmpty else { fatalError("stream did not deliver multiple matching chunks") }
        print("PASS: real Ollama stream, \(count) chunks; result saved incrementally")
    }
}
