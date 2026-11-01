import Foundation
import RebeccAICore

private actor ChatModel: OllamaChatting {
    let id: String
    var schemas: [Int] = []
    var histories: [[OllamaMessage]] = []
    init(id: String) { self.id = id }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        schemas.append(tools.count); histories.append(messages)
        let replies = ["28": "День был ярким. А твой как?", "29": "Давай, я твоя девушка в нашей игре. С чего начнём?", "30": "Смотри, огни Найт-Сити под нами. Давай останемся на крыше ещё немного.", "31": "Жаль, что тебе грустно. Хочешь поговорить?", "32a": "Telegram был бы быстрым курьером с сумкой писем.", "32b": "Telegram — мессенджер для сообщений, групп и каналов."]
        return OllamaMessage(role: "assistant", content: replies[id]!)
    }
}
private actor ChatRunner: ToolInvoking {
    var calls: [String] = []
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue { calls.append(name); throw ToolRunnerError.unknownTool }
}
@main struct ChatProbe {
    static func main() async {
        do { try await run() } catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    static func run() async throws {
        guard CommandLine.arguments.count == 3, let data = CommandLine.arguments[2].data(using: .utf8), let inputs = try? JSONDecoder().decode([String].self, from: data), !inputs.isEmpty else { throw ConversationError.invalidTurn }
        let id = CommandLine.arguments[1], model = ChatModel(id: id), runner = ChatRunner(), loop = ToolLoop(model: model, runner: runner)
        var history = ConversationHistory(), replies: [String] = []
        for input in inputs {
            let result = try await loop.run(text: input, history: history, settings: ModelSettings(), context: ToolContext())
            replies.append(result.reply); try history.append(result.turn)
        }
        let calls = await runner.calls, schemas = await model.schemas, histories = await model.histories
        let continued = inputs.count < 2 || histories.last?.contains(where: { $0.content == inputs[0] }) == true
        let output: ToolValue = .object(["replies": .array(replies.map(ToolValue.string)), "calls": .array(calls.map(ToolValue.string)), "schemas": .array(schemas.map(ToolValue.integer)), "continued": .boolean(continued)])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
