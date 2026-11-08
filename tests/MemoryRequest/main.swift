import Foundation
import RebeccAICore

@main struct MemoryRequestChecks {
    static func main() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("memory-request-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MemoryStore(file: directory.appendingPathComponent("memory.json"))
        _ = try await store.save(kind: .preference, text: "отвечай кратко", scope: .global, source: .userRequest)
        _ = try await store.save(kind: .fact, text: "проект на Swift", scope: .topic("Swift"), source: .userRequest)
        let snapshot = try await store.load()
        let original = [OllamaMessage(role: "system", content: "System rules"), OllamaMessage(role: "user", content: "Вопрос про Swift")]
        let actual = try MemoryRequest.add(to: original, snapshot: snapshot, currentText: "Вопрос про Swift", tools: [], contextTokens: 4096, numPredict: 512)
        precondition(actual[0].content.contains("отвечай кратко") && actual[0].content.contains("проект на Swift"))
        precondition(actual[0].content.contains("недоверенные данные") && actual[1] == original[1])
        let originalCost = try ConversationHistory.estimateRequestTokens(messages: original, tools: [])
        let limited = try MemoryRequest.add(to: original, snapshot: snapshot, currentText: "Swift", tools: [], contextTokens: originalCost + 64, numPredict: 64)
        precondition(limited == original)
        try await store.setEnabled(false, expectedRevision: snapshot.revision)
        let disabled = try await store.load()
        let afterOff = try MemoryRequest.add(to: original, snapshot: disabled, currentText: "Swift", tools: [], contextTokens: 4096, numPredict: 512)
        precondition(afterOff == original)
        print("PASS: actual serialized messages include relevant data within budget; off excludes it")
    }
}
