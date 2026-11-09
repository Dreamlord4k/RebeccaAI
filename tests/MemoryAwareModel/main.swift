import Foundation
import RebeccAICore

actor CaptureModel: OllamaStreaming {
    var last: [OllamaMessage] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        last = messages; return OllamaMessage(role: "assistant", content: "OK")
    }
    func streamChat(messages: [OllamaMessage], settings: ModelSettings, onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        last = messages; await onDelta("OK"); return OllamaMessage(role: "assistant", content: "OK")
    }
}
actor WarningCapture {
    private(set) var messages: [String] = []
    func add(_ message: String) { messages.append(message) }
    func count() -> Int { messages.count }
}

struct CancellingMemory: MemorySnapshotProviding {
    func list() async throws -> MemorySnapshot { throw CancellationError() }
}

@main struct MemoryAwareModelChecks {
    static func main() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("memory-model-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MemoryStore(file: root.appendingPathComponent("memory.json"))
        let service = MemoryService(store: store)
        let saved = try await service.remember(text: "предпочитаю краткие ответы", kind: .preference, scope: .global)
        let model = CaptureModel()
        let adapter = MemoryAwareModel(underlying: model, memory: service, currentText: "Привет")
        let messages = [OllamaMessage(role: "system", content: "System rules"), OllamaMessage(role: "user", content: "Привет")]
        let settings = ModelSettings()
        _ = try await adapter.chat(messages: messages, tools: [], settings: settings)
        var actual = await model.last
        precondition(actual[0].content.contains(saved.text))
        _ = try await adapter.streamChat(messages: messages, settings: settings, onDelta: { _ in })
        actual = await model.last
        precondition(actual[0].content.contains(saved.text))
        try await service.forget(id: saved.id, revision: saved.revision)
        _ = try await adapter.chat(messages: messages, tools: [], settings: settings)
        actual = await model.last
        precondition(!actual[0].content.contains(saved.text))
        let another = try await service.remember(text: "другая запись", kind: .fact, scope: .global)
        let snapshot = try await service.list()
        try await service.setEnabled(false, revision: snapshot.revision)
        _ = try await adapter.streamChat(messages: messages, settings: settings, onDelta: { _ in })
        actual = await model.last
        precondition(!actual[0].content.contains(another.text))
        let corrupt = root.appendingPathComponent("corrupt-memory.json")
        let damaged = Data("{broken".utf8)
        try damaged.write(to: corrupt)
        let corruptService = MemoryService(store: MemoryStore(file: corrupt))
        let warnings = WarningCapture()
        let corruptAdapter = MemoryAwareModel(underlying: model, memory: corruptService, currentText: "Привет",
                                              onUnavailable: { message in
                                                  Task { await warnings.add(message) }
                                              })
        _ = try await corruptAdapter.chat(messages: messages, tools: [], settings: settings)
        actual = await model.last
        precondition(actual == messages, "corrupt memory must not add a memory block")
        _ = try await corruptAdapter.streamChat(messages: messages, settings: settings, onDelta: { _ in })
        actual = await model.last
        precondition(actual == messages, "corrupt memory must not break streaming chat")
        try await Task.sleep(for: .milliseconds(50))
        let warningCount = await warnings.count()
        precondition(warningCount == 1, "memory warning must be reported once per request")
        let fallbackAddress = try await corruptService.resolvedAddress(legacyNames: ["Старое имя"])
        precondition(fallbackAddress == "Старое имя", "corrupt memory should fall back to the legacy address")
        do {
            _ = try await corruptService.remember(text: "не должно сохраниться", kind: .fact, scope: .global)
            fatalError("memory mutation must fail on a corrupt store")
        } catch {}
        let afterCorruption = try Data(contentsOf: corrupt)
        precondition(afterCorruption == damaged, "corrupt memory file must remain untouched")
        let cancelledWarnings = WarningCapture()
        let cancellingAdapter = MemoryAwareModel(underlying: model, memory: CancellingMemory(), currentText: "Привет",
                                                 onUnavailable: { message in
                                                     Task { await cancelledWarnings.add(message) }
                                                 })
        var cancelled = false
        do {
            _ = try await cancellingAdapter.chat(messages: messages, tools: [], settings: settings)
        } catch is CancellationError {
            cancelled = true
        } catch {}
        try await Task.sleep(for: .milliseconds(50))
        let cancelledWarningCount = await cancelledWarnings.count()
        precondition(cancelled, "memory CancellationError must propagate")
        precondition(cancelledWarningCount == 0, "cancellation is not a memory warning")
        let cancellingService = MemoryService(store: store, reader: CancellingMemory())
        var addressCancelled = false
        do {
            _ = try await cancellingService.resolvedAddress(legacyNames: ["Старое имя"])
        } catch is CancellationError {
            addressCancelled = true
        } catch {}
        precondition(addressCancelled, "resolvedAddress CancellationError must propagate")
        print("PASS: memory cancellation propagates without a warning")
        print("PASS: corrupt memory degrades chat while mutations stay safe")
        print("PASS: actual chat and stream requests include memory; forget and off affect next call")
    }
}
