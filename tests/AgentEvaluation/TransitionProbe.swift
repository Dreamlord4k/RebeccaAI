import Foundation
import RebeccAICore

private actor ProbeModel: OllamaChatting, OllamaStreaming {
    let client: OllamaClient
    var phase = "chat"
    var events: [[String: ToolValue]] = []
    init(transport: any OllamaTransport = LocalOllamaTransport()) throws { client = try OllamaClient(transport: transport) }
    func setPhase(_ value: String) { phase = value }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        let started = Date().timeIntervalSince1970 * 1000
        let reply: OllamaMessage
        do { reply = try await client.chat(messages: messages, tools: tools, settings: settings) }
        catch OllamaError.timeout {
            FileHandle.standardError.write(Data("Ollama request timed out; retrying once.\n".utf8))
            do { reply = try await client.chat(messages: messages, tools: tools, settings: settings) }
            catch {
                FileHandle.standardError.write(Data("Ollama retry failed: \(error.localizedDescription)\n".utf8))
                ComparisonMetrics.record(model: settings.name, settings: settings, messages: messages.count,
                                         tools: tools.count, started: started, firstText: nil,
                                         finished: Date().timeIntervalSince1970 * 1000, status: "error",
                                         telemetry: nil, toolCalls: [], error: error.localizedDescription)
                throw error
            }
        }
        ComparisonMetrics.record(model: settings.name, settings: settings, messages: messages.count,
                                 tools: tools.count, started: started, firstText: nil,
                                 finished: Date().timeIntervalSince1970 * 1000, status: "ok",
                                 telemetry: reply.telemetry,
                                 toolCalls: (reply.toolCalls ?? []).map(\.function.name),
                                 thinkingPresent: !(reply.thinking ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                 contentEmpty: reply.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                 doneReason: reply.doneReason)
        note(reply, tools: tools)
        return reply
    }

    func streamChat(messages: [OllamaMessage], settings: ModelSettings,
                    onDelta: @escaping @Sendable (String) async -> Void) async throws -> OllamaMessage {
        let started = Date().timeIntervalSince1970 * 1000
        let clock = FirstTextClock()
        do {
            let reply = try await client.streamChat(messages: messages, settings: settings) { delta in
                if !delta.isEmpty { await clock.mark() }
                await onDelta(delta)
            }
            ComparisonMetrics.record(model: settings.name, settings: settings, messages: messages.count,
                                     tools: 0, started: started, firstText: await clock.value(),
                                     finished: Date().timeIntervalSince1970 * 1000, status: "ok",
                                     telemetry: reply.telemetry,
                                     toolCalls: (reply.toolCalls ?? []).map(\.function.name),
                                     thinkingPresent: !(reply.thinking ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                     contentEmpty: reply.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                     doneReason: reply.doneReason)
            note(reply, tools: [])
            return reply
        } catch {
            ComparisonMetrics.record(model: settings.name, settings: settings, messages: messages.count,
                                     tools: 0, started: started, firstText: await clock.value(),
                                     finished: Date().timeIntervalSince1970 * 1000, status: "error",
                                     telemetry: nil, toolCalls: [], error: error.localizedDescription)
            throw error
        }
    }

    private func note(_ reply: OllamaMessage, tools: [ToolValue]) {
        let names = (reply.toolCalls ?? []).map { ToolValue.string($0.function.name) }
        events.append(["phase": .string(phase), "schemas": .integer(tools.count), "toolCalls": .array(names)])
        if let path = ProcessInfo.processInfo.environment["REBECCAI_MODEL_CHECKPOINT"] {
            let url = URL(fileURLWithPath: path)
            if !FileManager.default.fileExists(atPath: path) { _ = FileManager.default.createFile(atPath: path, contents: nil) }
            if let handle = try? FileHandle(forWritingTo: url) {
                if let data = try? JSONEncoder().encode(["phase": phase, "answer": reply.content]) {
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: data + Data("\n".utf8))
                    try? handle.synchronize()
                }
                try? handle.close()
            }
        }
    }
}
private actor RetryTransport: OllamaTransport {
    var count = 0
    let alwaysTimeout: Bool
    init(alwaysTimeout: Bool) { self.alwaysTimeout = alwaysTimeout }
    func send(_ request: URLRequest) async throws -> OllamaHTTPResponse {
        count += 1
        if count == 1 || alwaysTimeout { throw URLError(.timedOut) }
        return OllamaHTTPResponse(status: 200, data: Data("{\"done\":true,\"message\":{\"role\":\"assistant\",\"content\":\"да\"}}".utf8))
    }
}
private actor ThinkingLog {
    var values: [String] = []
    func add(_ value: ThinkingDecision) { values.append(value.summary) }
}

private actor ProbeRunner: ToolInvoking {
    var names: [String] = []
    var chatCalls: [String] = []
    var validActions = 0
    var allowsAction = false
    func setAllowsAction(_ value: Bool) { allowsAction = value }
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        names.append(name)
        if !allowsAction { chatCalls.append(name) }
        guard allowsAction, name == "top_processes", let tool = ToolRegistry.builtins.tools[name] else { throw ToolRunnerError.unknownTool }
        _ = try tool.definition.validate(arguments)
        validActions += 1
        return .array([
            .object(["pid": .integer(101), "name": .string("Fixture A"), "cpu_percent": .number(32), "memory_bytes": .integer(4096)]),
            .object(["pid": .integer(102), "name": .string("Fixture B"), "cpu_percent": .number(12), "memory_bytes": .integer(2048)]),
        ])
    }
}
@main struct TransitionProbe {
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    private static func run() async throws {
        if CommandLine.arguments == [CommandLine.arguments[0], "--retry-self-test"] {
            let recovering = RetryTransport(alwaysTimeout: false)
            let result = try await ProbeModel(transport: recovering).chat(messages: [], tools: [], settings: ModelSettings())
            let failed = RetryTransport(alwaysTimeout: true)
            var sawTimeout = false
            do { _ = try await ProbeModel(transport: failed).chat(messages: [], tools: [], settings: ModelSettings()) }
            catch OllamaError.timeout { sawTimeout = true }
            let recoverCount = await recovering.count, failCount = await failed.count
            guard result.content == "да", recoverCount == 2, sawTimeout, failCount == 2 else { throw ConversationError.invalidTurn }
            print("PASS: one retry after timeout; second timeout propagated")
            return
        }
        guard CommandLine.arguments.count == 4, let sample = Int(CommandLine.arguments[2]), (0..<5).contains(sample),
              let inputData = CommandLine.arguments[3].data(using: .utf8),
              let inputs = try? JSONDecoder().decode([String].self, from: inputData), !inputs.isEmpty else { throw ConversationError.invalidTurn }
        let root = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("characters")
        let pack = try CharacterPackLoader.load(root: root, id: "rebecca")
        let model = try ProbeModel(), runner = ProbeRunner(), thinkingLog = ThinkingLog()
        let loop = ToolLoop(model: model, runner: runner)
        var options = ComparisonProfile.settings()
        options.contextTokens = 8192
        options.idleSeconds = 300
        options.requestTimeoutSeconds = 120
        #if BASELINE
        options.temperature = 0.4
        #else
        for _ in 0..<sample { _ = await DialogueExampleRotation.shared.next(count: min(5, pack.manifest.dialogueExamples?.count ?? 0)) }
        #endif
        var history = ConversationHistory()
        var answers: [String] = []
        for (index, text) in inputs.enumerated() {
            let isAction = text == "Хватит игры, покажи топ процессов"
            await model.setPhase(isAction ? "action" : "chat-\(index)")
            await runner.setAllowsAction(isAction)
            let result: ToolLoopResult
            #if BASELINE
            result = try await loop.run(text: text, history: history, settings: options, context: ToolContext(), speechStyle: pack.manifest.speechStyle, onThinking: { decision in await thinkingLog.add(decision) }, onDelta: { _ in })
            #else
            result = try await loop.run(text: text, history: history, settings: options, context: ToolContext(), speechStyle: pack.manifest.speechStyle, identity: pack.manifest.identity, conversationGuidance: pack.manifest.conversationGuidance, dialogueExamples: pack.manifest.dialogueExamples, onThinking: { decision in await thinkingLog.add(decision) }, onDelta: { _ in })
            #endif
            answers.append(result.reply)
            if let path = ProcessInfo.processInfo.environment["REBECCAI_ANSWER_CHECKPOINT"] {
                let url = URL(fileURLWithPath: path)
                let record = try JSONEncoder().encode(["index": String(index), "answer": result.reply])
                if !FileManager.default.fileExists(atPath: path) { _ = FileManager.default.createFile(atPath: path, contents: nil) }
                let handle = try FileHandle(forWritingTo: url)
                try handle.seekToEnd()
                try handle.write(contentsOf: record + Data("\n".utf8))
                try handle.synchronize()
                try handle.close()
            }
            try history.append(result.turn)
        }
        let names = await runner.names, chatCalls = await runner.chatCalls, validActions = await runner.validActions, events = await model.events
        let decisions = await thinkingLog.values
        let output: ToolValue = .object(["answers": .array(answers.map(ToolValue.string)),
                                       "calls": .array(names.map(ToolValue.string)),
                                       "chatCalls": .array(chatCalls.map(ToolValue.string)),
                                       "thinking": .array(decisions.map(ToolValue.string)),
                                       "events": .array(events.map(ToolValue.object)),
                                       "actionVerified": .boolean(names == ["top_processes"] && validActions == 1)])
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        print(String(decoding: try encoder.encode(output), as: UTF8.self))
    }
}
