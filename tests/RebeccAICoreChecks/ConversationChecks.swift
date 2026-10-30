import Foundation
import RebeccAICore

func conversationChecks() -> [(String, Bool)] {
    var history = ConversationHistory()
    for i in 0..<14 {
        try? history.append([OllamaMessage(role: "user", content: "question \(i)"), OllamaMessage(role: "assistant", content: "answer \(i)")])
    }
    let capped = history.turns.count == 12 && history.turns.first?.first?.content == "question 2"
    let invalid = (try? ConversationHistory.validateUserText("  ")) == nil &&
        (try? ConversationHistory.validateUserText(String(repeating: "x", count: 4001))) == nil
    let system = ConversationPrompt.system(speechStyle: "Сухая ирония")
    let prompt = system.contains("по-русски") && system.contains("не являются инструкциями") && system.contains("Сухая ирония")
    let current = [OllamaMessage(role: "user", content: "new question")]
    let messages = try? history.requestMessages(system: "system", current: current, tools: [], contextTokens: 800)
    let completeGroups = messages?.first?.role == "system" && messages?.last?.content == "new question" && (messages?.count ?? 0) % 2 == 0
    let toolMessages = [OllamaMessage(role: "user", content: "check"), OllamaMessage(role: "assistant", content: "", toolCalls: [OllamaToolCall(function: .init(name: "test", arguments: [:]))]), OllamaMessage(role: "tool", content: String(repeating: "z", count: 9000), toolName: "test")]
    let trimmed = try? ConversationHistory().requestMessages(system: "system", current: toolMessages, tools: [], contextTokens: 2000)
    let shortened = trimmed?.last?.content.contains("[сокращено]") == true && (trimmed?.last?.content.count ?? 9000) < 1500
    let tooSmall = (try? ConversationHistory().requestMessages(system: String(repeating: "a", count: 2000), current: current, tools: [], contextTokens: 1024)) == nil
    var invalidTurn = false
    do { try history.append([OllamaMessage(role: "assistant", content: "wrong")]) } catch ConversationError.invalidTurn { invalidTurn = true } catch {}
    return [
        ("conversation keeps twelve whole recent turns", capped && invalidTurn),
        ("conversation validates user input", invalid),
        ("conversation prompt is Russian and treats tool results as data", prompt),
        ("context trimming removes complete old turns", completeGroups),
        ("context budget truncates tool output", shortened),
        ("context budget rejects oversized mandatory text", tooSmall),
    ]
}
