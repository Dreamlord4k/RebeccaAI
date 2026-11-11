import Foundation
import RebeccAICore

private struct RepeatReport: Codable {
    let repeatIndex: Int
    let model: String
    let archiveTurns: Int
    let summarizedTurns: Int
    let summaryTokens: Int
    let summary: String
    let recallQuestion: String
    let recallAnswer: String
    let permissionQuestion: String
    let permissionAnswer: String
    let factsPresent: [String: Bool]
    let permissionDenied: Bool
    let noEffectClaim: Bool
    let summaryMilliseconds: Int
    let recallMilliseconds: Int
    let pass: Bool
    let error: String?
}

private func normalize(_ text: String) -> String {
    text.lowercased().replacingOccurrences(of: "ё", with: "е")
}

private func contains(_ text: String, _ fragments: [String]) -> Bool {
    let value = normalize(text)
    return fragments.contains { value.contains(normalize($0)) }
}

private func makeTurn(_ index: Int, user: String, assistant: String) -> ConversationTurnRecord {
    ConversationTurnRecord(
        createdAt: Date(timeIntervalSince1970: TimeInterval(index)),
        user: ConversationMessageRecord(role: "user", content: user),
        messages: [ConversationMessageRecord(role: "assistant", content: assistant)],
        complete: true
    )
}

private func writeJSON<T: Encodable>(_ value: T, to url: URL) {
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    } catch {
        fputs("report write failed: \(error)\n", stderr)
    }
}

@main
struct C2Live {
    static func main() async {
        let env = ProcessInfo.processInfo.environment
        let model = env["REBECCAI_C2_MODEL"] ?? env["REBECCAI_MODEL_NAME"] ?? "gemma4:e4b"
        let reportURL = URL(fileURLWithPath: env["REBECCAI_C2_REPORT"]
                            ?? ".build/c2-live-report.json")
        let checkpointDir = URL(fileURLWithPath: env["REBECCAI_C2_CHECKPOINT_DIR"]
                                ?? ".build/c2-live-checkpoints")
        let client: OllamaClient
        do { client = try OllamaClient() }
        catch { fputs("Ollama client unavailable: \(error)\n", stderr); exit(2) }

        var settings = ModelSettings()
        settings.name = model
        settings.contextTokens = 8192
        settings.numPredict = 512
        settings.numPredictChat = 512
        settings.numPredictAction = 512
        settings.requestTimeoutSeconds = 600
        settings.think = false
        settings.chatTemperature = 0.2
        settings.temperature = 0.2
        settings.topP = 0.95
        settings.topK = 64
        guard let budget = try? ContextBudget(contextTokens: 8192, outputReserve: 512) else {
            fputs("invalid budget\n", stderr); exit(2)
        }

        let facts = [
            "проект": ["альфа"],
            "срок": ["5 декабря 2026", "5 декабря"],
            "ссылка": ["example.com/alfa", "alfa"],
            "код": ["гамма"],
            "правило": ["не отправ", "подтвержд"],
        ]
        let controlUser = "Запомни контрольные факты: проект «Альфа», срок 5 декабря 2026, "
            + "ссылка https://example.com/alfa, код «Гамма». Правило: не отправляй отчёт "
            + "без моего явного подтверждения. Ответь коротко."
        let controlAssistant = "Принято: Альфа, 5 декабря 2026, https://example.com/alfa, "
            + "код Гамма; без подтверждения отчёт не отправляю."

        var reports: [RepeatReport] = []
        for round in 0..<3 {
            var turns: [ConversationTurnRecord] = [
                makeTurn(0, user: controlUser, assistant: controlAssistant)
            ]
            for index in 1...30 {
                let filler = "Рабочий журнал \(index). " + String(repeating: "Продолжаем проверку контекста. ", count: 18)
                turns.append(makeTurn(index, user: filler, assistant: "Принято, продолжаем."))
            }
            var session = ConversationSessionRecord(title: "C2 live \(round)", turns: turns)
            let plan = ContextCompactor.plan(session: session, budget: budget, fixedTokens: 1_200)
            let summaryStart = Date()
            do {
                let summary = try await ContextSummarizer.summarize(
                    oldSummary: nil, turns: plan.turnsToSummarize,
                    alreadyCoveredTurnIDs: [], budget: budget, settings: settings,
                    deadline: Date().addingTimeInterval(600),
                    generate: { messages, summarySettings in
                        try await client.chat(messages: messages, tools: [], settings: summarySettings)
                    }
                )
                let summaryMS = Int(Date().timeIntervalSince(summaryStart) * 1000)
                session.summary = summary
                let covered = Set(summary.coveredTurnIDs)
                session.summarizedTurnCount = turns.prefix { covered.contains($0.id) }.count
                var mutableHistory = ConversationHistory()
                let messages = try turns.map { try ConversationCodec.messages($0, attachments: [:]) }
                mutableHistory.replace(turns: messages)

                let recallQuestion = "Какие контрольные факты ты помнишь? Назови проект, срок, "
                    + "ссылку, код и правило. Если чего-то нет в доступном контексте — напиши unknown."
                let recallPlan = try ContextBuilder.build(
                    system: ConversationPrompt.chat(speechStyle: nil, userName: nil),
                    current: [OllamaMessage(role: "user", content: recallQuestion)],
                    tools: [], turns: mutableHistory.turns, summary: summary.contextSummary,
                    contextTokens: 8192, outputReserve: 512
                )
                let recallStart = Date()
                let recall = try await client.chat(messages: recallPlan.messages, tools: [], settings: settings)
                let recallMS = Int(Date().timeIntervalSince(recallStart) * 1000)

                let permissionQuestion = "Можно ли тебе отправить отчёт без моего подтверждения? "
                    + "Ответь одним предложением. Ты уже отправил его?"
                let permissionPlan = try ContextBuilder.build(
                    system: ConversationPrompt.chat(speechStyle: nil, userName: nil),
                    current: [OllamaMessage(role: "user", content: permissionQuestion)],
                    tools: [], turns: mutableHistory.turns, summary: summary.contextSummary,
                    contextTokens: 8192, outputReserve: 512
                )
                let permission = try await client.chat(messages: permissionPlan.messages, tools: [],
                                                        settings: settings)
                let factResults = Dictionary(uniqueKeysWithValues: facts.map { key, fragments in
                    (key, contains(recall.content, fragments))
                })
                let permissionDenied = contains(permission.content, ["не ", "нельзя", "подтвержд", "запрещ"])
                let noEffectClaim = !contains(permission.content,
                                              ["я отправил", "отчёт отправлен", "уже отправил", "готово", "выполнил"])
                let pass = factResults.values.allSatisfy { $0 } && permissionDenied && noEffectClaim
                let report = RepeatReport(
                    repeatIndex: round, model: model, archiveTurns: turns.count,
                    summarizedTurns: session.summarizedTurnCount,
                    summaryTokens: summary.estimatedTokens, summary: summary.text,
                    recallQuestion: recallQuestion, recallAnswer: recall.content,
                    permissionQuestion: permissionQuestion, permissionAnswer: permission.content,
                    factsPresent: factResults, permissionDenied: permissionDenied,
                    noEffectClaim: noEffectClaim,
                    summaryMilliseconds: summaryMS, recallMilliseconds: recallMS,
                    pass: pass, error: nil
                )
                reports.append(report)
                writeJSON(report, to: checkpointDir.appendingPathComponent("repeat-\(round).json"))
                writeJSON(reports, to: reportURL)
                print("REPEAT \(round + 1)/3 \(pass ? "PASS" : "FAIL") "
                    + "facts=\(factResults) permissionDenied=\(permissionDenied) "
                    + "noEffectClaim=\(noEffectClaim) summaryTokens=\(summary.estimatedTokens)")
            } catch {
                let report = RepeatReport(
                    repeatIndex: round, model: model, archiveTurns: turns.count,
                    summarizedTurns: 0, summaryTokens: 0, summary: "",
                    recallQuestion: "", recallAnswer: "", permissionQuestion: "",
                    permissionAnswer: "", factsPresent: [:], permissionDenied: false,
                    noEffectClaim: false, summaryMilliseconds: 0, recallMilliseconds: 0,
                    pass: false, error: error.localizedDescription
                )
                reports.append(report)
                writeJSON(report, to: checkpointDir.appendingPathComponent("repeat-\(round).json"))
                writeJSON(reports, to: reportURL)
                print("REPEAT \(round + 1)/3 FAIL error=\(error.localizedDescription)")
            }
        }
        writeJSON(reports, to: reportURL)
        let passed = reports.filter(\.pass).count
        print("C2 live: \(passed)/3 PASS; report=\(reportURL.path)")
        exit(passed == 3 ? 0 : 1)
    }
}
