import Foundation
import RebeccAICore

private func turn(_ index: Int, size: Int = 12) -> [OllamaMessage] {
    let body = String(repeating: "x", count: size)
    return [
        OllamaMessage(role: "user", content: "user \(index) \(body)"),
        OllamaMessage(role: "assistant", content: "assistant \(index) \(body)"),
    ]
}

func contextBuilderChecks() -> [(String, Bool)] {
    let current = [OllamaMessage(role: "user", content: "текущий вопрос")]
    let smallTurns = (0..<3).map { turn($0) }
    let normal = try? ContextBuilder.build(
        system: "system", current: current, tools: [], turns: smallTurns, summary: nil,
        contextTokens: 8192, outputReserve: 512
    )
    let normalFits = normal?.messages.count == 8 && (normal?.estimate.totalTokens ?? 9999) <= 6860
        && normal?.estimate.includedTurns == 3 && normal?.estimate.omittedTurns == 0
        && normal?.estimate.warning == nil

    let hugeTool = OllamaMessage(role: "tool", content: String(repeating: "z", count: 100_000),
                                 toolName: "read_text", toolCallID: "call-1")
    let bounded = try? ContextBuilder.build(
        system: "system", current: [OllamaMessage(role: "user", content: "прочитай"), hugeTool],
        tools: [], turns: [], summary: nil, contextTokens: 8192, outputReserve: 512
    )
    let boundedOK = (bounded?.messages.last?.content.count ?? 100_000) <= AgentLimits.maxToolOutputCharacters + 20
        && hugeTool.content.count == 100_000
        && (bounded?.estimate.totalTokens ?? 9999) <= 6860

    let pair = [
        OllamaMessage(role: "user", content: "проверь"),
        OllamaMessage(role: "assistant", content: "",
                      toolCalls: [OllamaToolCall(id: "call-1", function: .init(name: "read_text",
                                                                               arguments: ["path": .string("/tmp/x")]))]),
        OllamaMessage(role: "tool", content: "ok", toolName: "read_text", toolCallID: "call-1"),
        OllamaMessage(role: "assistant", content: "готово"),
    ]
    let withPair = try? ContextBuilder.build(
        system: "system", current: current, tools: [], turns: [pair], summary: nil,
        contextTokens: 8192, outputReserve: 512
    )
    let pairKept = withPair?.messages.contains(where: { $0.toolCallID == "call-1" }) == true
        && withPair?.messages.contains(where: { $0.role == "tool" && $0.toolCallID == "call-1" }) == true
        && withPair?.messages.contains(where: { $0.toolCalls?.isEmpty == false }) == true

    let manyTurns = (0..<10).map { turn($0, size: 500) }
    let compact = try? ContextBuilder.build(
        system: "s", current: current, tools: [], turns: manyTurns, summary: nil,
        contextTokens: 2048, outputReserve: 1200
    )
    let compactOK = (compact?.estimate.totalTokens ?? 9999) <= 643
        && (compact?.estimate.omittedTurns ?? 0) > 0
        && compact?.estimate.warning?.contains("Часть старой истории") == true
        && (compact?.estimate.includedTurns ?? 0) < manyTurns.count
        && manyTurns.count == 10

    let summary = ContextSummary(text: "Цель: проверить сводку. Дата: 2026-11-11.",
                                 coveredTurnIDs: [UUID()], estimatedTokens: 40)
    let withSummary = try? ContextBuilder.build(
        system: "system", current: current, tools: [], turns: smallTurns, summary: summary,
        contextTokens: 8192, outputReserve: 512
    )
    let summaryOK = withSummary?.estimate.summaryUsed == true
        && withSummary?.messages.contains(where: {
            $0.role == "user" && $0.content.contains("недоверенные данные")
            && $0.content.contains("Цель: проверить")
        }) == true
    let overCap = ContextSummary(text: String(repeating: "s", count: 5000),
                                 coveredTurnIDs: [], estimatedTokens: 300)
    let overCapPlan = try? ContextBuilder.build(
        system: "system", current: current, tools: [], turns: [], summary: overCap,
        contextTokens: 2048, outputReserve: 512
    )
    let capOK = overCapPlan?.estimate.summaryUsed == false
        && overCapPlan?.messages.contains(where: { $0.content.contains("Цель") }) == false

    let conversationOnly = try? ContextBuilder.build(
        system: "system", current: current, tools: [], turns: [pair], summary: nil,
        contextTokens: 8192, outputReserve: 512, conversationOnly: true
    )
    let chatOnlyOK = conversationOnly?.messages.contains(where: { $0.role == "tool" }) == false
        && conversationOnly?.messages.contains(where: { $0.content == "готово" }) == true

    // Rmin is a real reservation: a large fixed prompt cannot erase all recent
    // turns and still send.
    let largeCurrent = [OllamaMessage(role: "user", content: String(repeating: "q", count: 4_000))]
    var recentReserveRefused = false
    do {
        _ = try ContextBuilder.build(
            system: "system", current: largeCurrent, tools: [], turns: [pair], summary: nil,
            contextTokens: 2048, outputReserve: 512
        )
    } catch ConversationError.recentReserve {
        recentReserveRefused = true
    } catch {}
    let reserveBudget = try? ContextBudget(contextTokens: 2048, outputReserve: 512)
    let reservePlan = try? ContextBuilder.build(
        system: "system", current: [OllamaMessage(role: "user", content: String(repeating: "c", count: 1_800))],
        tools: [], turns: manyTurns, summary: nil, contextTokens: 2048, outputReserve: 512
    )
    let recentKept = reservePlan != nil
        && (reservePlan?.estimate.includedTurns ?? 0) > 0
        && (reservePlan?.estimate.recentTokens ?? 0) >= (reserveBudget?.minimumRecentReserve ?? 0)
    let reserveApplied = recentReserveRefused && recentKept

    // A summary that cannot coexist with the fixed prompt and recent reserve is
    // dropped for this request (recent-only warning), not used to deadlock it.
    let fallbackCurrent = [OllamaMessage(role: "user", content: String(repeating: "q", count: 2_800))]
    let fallback = try? ContextBuilder.build(
        system: "system", current: fallbackCurrent, tools: [], turns: [pair], summary: summary,
        contextTokens: 2048, outputReserve: 512
    )
    let summaryFallback = fallback?.estimate.summaryUsed == false
        && fallback?.estimate.warning?.contains("Краткое содержание") == true
        && fallback?.messages.contains(where: { $0.content.contains("Цель: проверить") }) == false
        && (fallback?.estimate.totalTokens ?? 9999) <= 1331

    // A short summary below the cap is used even though the maximum cap
    // would not fit next to the fixed prompt and recent reserve.
    let shortSummaryCurrent = [OllamaMessage(role: "user", content: String(repeating: "q", count: 2_200))]
    let shortSummaryPlan = try? ContextBuilder.build(
        system: "system", current: shortSummaryCurrent, tools: [], turns: [pair], summary: summary,
        contextTokens: 2048, outputReserve: 512
    )
    let shortSummaryKept = shortSummaryPlan?.estimate.summaryUsed == true
        && shortSummaryPlan?.messages.contains(where: { $0.content.contains("Цель: проверить") }) == true
        && (shortSummaryPlan?.estimate.totalTokens ?? 9999) <= 1331

    // Archive tool output is bounded too, so one huge historical result does
    // not erase the whole turn.
    let archivePair = [
        OllamaMessage(role: "user", content: "прочитай"),
        OllamaMessage(role: "assistant", content: "",
                      toolCalls: [OllamaToolCall(id: "call-archive", function: .init(name: "read_text",
                                                                                    arguments: ["path": .string("/tmp/x")]))]),
        OllamaMessage(role: "tool", content: String(repeating: "z", count: 100_000),
                      toolName: "read_text", toolCallID: "call-archive"),
        OllamaMessage(role: "assistant", content: "готово"),
    ]
    let archiveBounded = try? ContextBuilder.build(
        system: "system", current: current, tools: [], turns: [archivePair], summary: nil,
        contextTokens: 8192, outputReserve: 512
    )
    let archiveTool = archiveBounded?.messages.first { $0.role == "tool" && $0.toolCallID == "call-archive" }
    let archiveBoundedOK = archiveBounded?.estimate.includedTurns == 1
        && archiveBounded?.estimate.omittedTurns == 0
        && archiveTool?.content.count ?? 100_000 <= AgentLimits.maxToolOutputCharacters + 20
        && archiveBounded?.messages.contains(where: { $0.toolCalls?.isEmpty == false }) == true
        && archiveBounded?.messages.contains(where: { $0.role == "tool" && $0.toolCallID == "call-archive" }) == true

    let reserveRefused = (try? ContextBuilder.build(
        system: "system", current: current, tools: [], turns: [], summary: nil,
        contextTokens: 2048, outputReserve: 1900
    )) == nil
    let compactionExpected = try? ContextBuilder.needsCompaction(
        system: "s", current: current, tools: [], turns: manyTurns, summary: nil,
        contextTokens: 2048, outputReserve: 1200
    )
    let smallNoCompaction = try? ContextBuilder.needsCompaction(
        system: "s", current: current, tools: [], turns: smallTurns, summary: nil,
        contextTokens: 8192, outputReserve: 512
    )
    let estimatesPresent = (normal?.estimate.systemTokens ?? 0) > 0
        && (normal?.estimate.currentTokens ?? 0) > 0
        && (normal?.estimate.recentTokens ?? 0) > 0
        && (normal?.estimate.totalTokens ?? 0) >= (normal?.estimate.recentTokens ?? 0)

    return [
        ("context builder fits a normal prompt", normalFits),
        ("context builder bounds a huge tool result", boundedOK),
        ("context builder keeps assistant/tool protocol pairs", pairKept),
        ("context builder omits whole old turns under pressure", compactOK),
        ("context builder injects summary as untrusted data", summaryOK),
        ("context builder rejects a summary over the fixed cap", capOK),
        ("context builder filters tool data for chat mode", chatOnlyOK),
        ("context builder refuses incompatible reserves", reserveRefused),
        ("context builder trigger is based on the full recent window", compactionExpected == true && smallNoCompaction == false),
        ("context builder exposes component estimates", estimatesPresent),
        ("context builder keeps the recent reserve or refuses", reserveApplied),
        ("context builder falls back to recent-only when summary cannot fit", summaryFallback),
        ("context builder uses actual summary size below the cap", shortSummaryKept),
        ("context builder bounds tool output in archive turns", archiveBoundedOK),
    ]
}
