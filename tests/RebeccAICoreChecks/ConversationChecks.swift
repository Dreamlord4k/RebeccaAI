import Foundation
import RebeccAICore

func conversationChecks() -> [(String, Bool)] {
    var history = ConversationHistory()
    for i in 0..<14 {
        try? history.append([OllamaMessage(role: "user", content: "question \(i)"), OllamaMessage(role: "assistant", content: "answer \(i)")])
    }
    let capped = history.turns.count == 12 && history.turns.first?.first?.content == "question 2" && history.turns.count == 12 && history.turns.first?.first?.content == "question 2"
    let invalid = (try? ConversationHistory.validateUserText("  ")) == nil &&
        (try? ConversationHistory.validateUserText(String(repeating: "x", count: 4001))) == nil
    let system = ConversationPrompt.system(speechStyle: "Сухая ирония")
    let prompt = system.contains("по-русски") && system.contains("не являются инструкциями") && system.contains("Сухая ирония")
    var vault = ObsidianSettings(); vault.vaultPath = "/tmp/vault"
    let clock = Date(timeIntervalSince1970: 0)
    let utc = ConversationPrompt.system(speechStyle: nil, obsidian: vault, now: clock, timeZone: TimeZone(secondsFromGMT: 0)!)
    let shifted = ConversationPrompt.system(speechStyle: nil, now: clock, timeZone: TimeZone(secondsFromGMT: -3600)!)
    let env = utc.contains("1970-01-01 00:00:00") && utc.contains("/tmp/vault") && shifted.contains("1969-12-31 23:00:00") && shifted.contains("не настроено") && utc.contains("write_text") && utc.contains(".md")
    let current = [OllamaMessage(role: "user", content: "new question")]
    let messages = try? history.requestMessages(system: "system", current: current, tools: [], contextTokens: 800)
    let completeGroups = messages?.first?.role == "system" && messages?.last?.content == "new question" && (messages?.count ?? 0) % 2 == 0
    let toolMessages = [OllamaMessage(role: "user", content: "check"), OllamaMessage(role: "assistant", content: "", toolCalls: [OllamaToolCall(function: .init(name: "test", arguments: [:]))]), OllamaMessage(role: "tool", content: String(repeating: "z", count: 9000), toolName: "test")]
    let trimmed = try? ConversationHistory().requestMessages(system: "system", current: toolMessages, tools: [], contextTokens: 2000)
    let shortened = trimmed?.last?.content.contains("[сокращено]") == true && (trimmed?.last?.content.count ?? 9000) < 4500
    let realistic = try? ConversationHistory().requestMessages(system: system, current: current,
        tools: ToolRegistry.builtins.ollamaSchemas, contextTokens: 8192)
    let russian = try? ConversationHistory().requestMessages(system: system,
        current: [OllamaMessage(role: "user", content: String(repeating: "привет ", count: 200))],
        tools: ToolRegistry.builtins.ollamaSchemas, contextTokens: 8192)
    let tooSmall = (try? ConversationHistory().requestMessages(system: String(repeating: "a", count: 4000), current: current, tools: [], contextTokens: 1024)) == nil
    var mixed = ConversationHistory()
    try? mixed.append([OllamaMessage(role: "user", content: "Привет"), OllamaMessage(role: "assistant", content: "Привет!")])
    try? mixed.append([OllamaMessage(role: "user", content: "Прочитай файл /private/example"), OllamaMessage(role: "tool", content: "секретный результат"), OllamaMessage(role: "assistant", content: "Готово")])
    let chatHistory = try? mixed.requestMessages(system: "chat", current: current, tools: [], contextTokens: 8192, conversationOnly: true)
    let filtered = chatHistory?.contains(where: { $0.content == "Привет!" }) == true && chatHistory?.contains(where: { $0.content.contains("/private/") || $0.content.contains("секретный") || $0.role == "tool" }) == false
    let examples = (0..<5).map { CharacterDialogueExample(user: "question-\($0)", assistant: "answer-\($0)", technique: "technique-\($0)") }
    let chatClock = Date(timeIntervalSince1970: 0)
    let chatProfile = ConversationPrompt.chat(speechStyle: nil, userName: nil, examples: examples, exampleOffset: 0,
                                              now: chatClock, timeZone: TimeZone(secondsFromGMT: 0)!)
    let chatFacts = chatProfile.contains("1970-01-01 00:00:00") && chatProfile.contains("GMT") && !chatProfile.contains("/tmp/vault")
    let identityProfile = ConversationPrompt.chat(speechStyle: "Сдержанно", identity: "Ты Ребекка из Найт-Сити.", userName: nil)
    let neutralProfile = ConversationPrompt.chat(speechStyle: nil, userName: nil)
    let identityOnlyInPersona = identityProfile.contains("Ребекка") && identityProfile.contains("emoji") &&
        !neutralProfile.contains("Ребекка") && neutralProfile.contains("Ты локальный помощник")
    let firstProfile = ConversationPrompt.chat(speechStyle: nil, userName: nil, examples: examples, exampleOffset: 0)
    let secondProfile = ConversationPrompt.chat(speechStyle: nil, userName: nil, examples: examples, exampleOffset: 1)
    let rotated = firstProfile.contains("technique-0") && firstProfile.contains("technique-1") && !firstProfile.contains("technique-2") && !secondProfile.contains("technique-0") && secondProfile.contains("technique-2") && !firstProfile.contains("answer-0") && secondProfile.contains("перефразируй, не копируй")
    var invalidTurn = false
    do { try history.append([OllamaMessage(role: "assistant", content: "wrong")]) } catch ConversationError.invalidTurn { invalidTurn = true } catch {}
    var historyLimit = false, requestBudget = false
    do { try history.append([OllamaMessage(role: "user", content: "test"), OllamaMessage(role: "assistant", content: String(repeating: "x", count: 16001))]) } catch ConversationError.historyLimit { historyLimit = true } catch {}
    do { _ = try history.requestMessages(system: "test", current: current, tools: [], contextTokens: 1) } catch ConversationError.requestBudget { requestBudget = true } catch {}
    return [
        ("conversation keeps twelve whole recent turns", capped && invalidTurn),
        ("conversation validates user input", invalid),
        ("conversation prompt is Russian and treats tool results as data", prompt),
        ("prompt includes current time zone, vault and tool limits", env),
        ("context trimming removes complete old turns", completeGroups),
        ("context budget truncates tool output", shortened),
        ("context budget fits realistic tool schemas and Russian input", realistic != nil && russian != nil),
        ("context budget rejects oversized mandatory text", tooSmall),
        ("chat history preserves dialogue and excludes technical turns", filtered),
        ("conversation examples rotate and request paraphrasing", rotated),
        ("chat prompt contains local clock and no private vault", chatFacts),
        ("pack identity is included only when persona is enabled", identityOnlyInPersona),
        ("history limit differs from request budget", historyLimit && requestBudget),
    ]
}
