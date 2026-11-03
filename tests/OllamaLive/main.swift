import Foundation
import RebeccAICore

actor Output {
    private var text = ""
    private var count = 0
    private var saveError: String?
    private let path: String
    init(path: String) { self.path = path }
    func add(_ delta: String) {
        count += 1
        text += delta
        do { try Data(text.utf8).write(to: URL(fileURLWithPath: path), options: .atomic) }
        catch { saveError = error.localizedDescription }
    }
    func result() -> (String, Int, String?) { (text, count, saveError) }
}

@main struct Check {
    static func main() async throws {
        let environment = ProcessInfo.processInfo.environment
        let output = Output(path: environment["REBECCAI_LIVE_OUTPUT"] ?? ".build/u5-live-partial.txt")
        let client = try OllamaClient()
        var settings = ModelSettings()
        settings.contextTokens = 2048
        settings.idleSeconds = 30
        let prompt = environment["REBECCAI_LIVE_PROMPT"] ?? "Напиши три коротких предложения по-русски о погоде."
        let result = try await client.streamChat(messages: [OllamaMessage(role: "user", content: prompt)], settings: settings) {
            await output.add($0)
        }
        let (assembled, count, saveError) = await output.result()
        guard saveError == nil else { fatalError("could not save live output: \(saveError!)") }
        guard count > 1, assembled == result.content, !assembled.isEmpty else { fatalError("stream did not deliver multiple matching chunks") }
        guard let telemetry = result.telemetry, (telemetry.promptTokens ?? 0) > 0,
              (telemetry.generatedTokens ?? 0) > 0, (telemetry.tokensPerSecond ?? 0) > 0 else { fatalError("missing model telemetry") }
        let runtime = try await client.runningModel(settings.name)
        print("PASS: real Ollama stream, \(count) chunks; token metrics present; server context \(runtime?.contextTokens.map(String.init) ?? "unknown")")
    }
}
