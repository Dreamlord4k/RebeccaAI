import Foundation
import RebeccAICore

private struct LiveRoute: Decodable {
    let id: String
    let taskID: String
    let request: String
}

private struct LiveTask: Decodable {
    let id: String
    let operation: String
    let expression: String
    let variables: [String]?
    let domain: String?
    let lower: String?
    let upper: String?
    let direction: String?
    let order: Int?
    let matrixB: String?
    let expectedStatus: String?
    let expectedExact: String?
    let expectedSolutions: [[String]]?
    let expectedFamily: String?
    let expectedMatrix: [[String]]?
    let expectedConditionsContains: [String]?
}

private struct LiveCall: Sendable {
    let name: String
    let arguments: [String: ToolValue]
    let result: ToolValue?
    let error: String?
}

private actor LiveCallLog {
    private var calls: [LiveCall] = []
    func start(_ name: String, _ arguments: [String: ToolValue]) {
        calls.append(LiveCall(name: name, arguments: arguments, result: nil, error: nil))
    }
    func finish(name: String, result: ToolValue?, error: String?) {
        guard let index = calls.lastIndex(where: { $0.name == name && $0.result == nil && $0.error == nil }) else { return }
        let call = calls[index]
        calls[index] = LiveCall(name: call.name, arguments: call.arguments, result: result, error: error)
    }
    func snapshot() -> [LiveCall] { calls }
    func reset() { calls.removeAll() }
}

private struct LiveRunner: ToolInvoking {
    let runner: ToolRunner
    let log: LiveCallLog
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource,
                context: ToolContext) async throws -> ToolValue {
        await log.start(name, arguments)
        guard name == "math" else {
            await log.finish(name: name, result: nil, error: "disallowed: \(name)")
            throw ToolLoopError.disallowedTool(name)
        }
        do {
            let value = try await runner.invoke(name: name, arguments: arguments, source: source, context: context)
            await log.finish(name: name, result: value, error: nil)
            return value
        } catch {
            await log.finish(name: name, result: nil, error: error.localizedDescription)
            throw error
        }
    }
}

private struct LiveDeny: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { false }
}

private struct LiveAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

private struct Checkpoint: Codable {
    let id: String
    let taskID: String
    let status: String
    let operation: String?
    let mathStatus: String?
    let exact: String?
    let expected: String?
    let error: String?
    let calls: [String]
    let arguments: String
    let reply: String
    let duration: Double
    let requestID: String
}

private func norm(_ value: String?) -> String {
    (value ?? "").replacingOccurrences(of: "**", with: "^").filter { !$0.isWhitespace }
}

private func loadJSONL<T: Decodable>(_ url: URL) throws -> [T] {
    let text = try String(contentsOf: url, encoding: .utf8)
    return try text.split(whereSeparator: { $0.isNewline }).map {
        try JSONDecoder().decode(T.self, from: Data($0.utf8))
    }
}

private func field(_ fields: [String: ToolValue], _ key: String) -> String? {
    guard case let .string(value)? = fields[key] else { return nil }
    return value
}

private func matrixRows(_ value: ToolValue?) -> [[String]]? {
    guard case let .array(rows)? = value else { return nil }
    return rows.compactMap { row in
        guard case let .array(values) = row else { return nil }
        return values.compactMap { value -> String? in
            if case let .string(text) = value { return text }
            return nil
        }
    }
}

private func solutionRows(_ value: ToolValue?, variables: [String]) -> [[String]]? {
    guard case let .array(items)? = value else { return nil }
    return items.compactMap { item -> [String]? in
        guard case let .object(fields) = item else { return nil }
        if variables.isEmpty { return fields.keys.sorted().compactMap { field(fields, $0) } }
        let values = variables.compactMap { field(fields, $0) }
        return values.count == variables.count ? values : nil
    }
}

private func matches(_ task: LiveTask, _ fields: [String: ToolValue]) -> Bool {
    let status = field(fields, "status") ?? ""
    switch task.expectedStatus {
    case "no-solution":
        return status == "no-solution"
    case "infinite-family":
        return status == "infinite-family"
            && norm(field(fields, "family")).contains(norm(task.expectedFamily))
    case "exact":
        if let expected = task.expectedExact, let actual = field(fields, "exact") {
            return norm(actual) == norm(expected)
        }
        if let expected = task.expectedSolutions {
            let variables = task.variables ?? []
            let actual = solutionRows(fields["solutions"], variables: variables) ?? []
            let left = actual.map { $0.map(norm).joined(separator: "|") }.sorted()
            let right = expected.map { $0.map(norm).joined(separator: "|") }.sorted()
            return left == right
        }
        if let expected = task.expectedMatrix {
            let actual = matrixRows(fields["matrix"]) ?? []
            return actual.map { $0.map(norm) } == expected.map { $0.map(norm) }
        }
        return false
    default:
        return false
    }
}

@main
struct MathLiveProbe {
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data("MATH LIVE FAILED: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func run() async throws {
        guard CommandLine.arguments.count == 4 else {
            throw NSError(domain: "MathLiveProbe", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "usage: probe <root> <checkpoint-dir> <report>"] )
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let checkpointDirectory = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let reportURL = URL(fileURLWithPath: CommandLine.arguments[3])
        try FileManager.default.createDirectory(at: checkpointDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: reportURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        var routes: [LiveRoute] = try loadJSONL(root.appendingPathComponent("tests/fixtures/math-routing.jsonl"))
        let tasks: [LiveTask] = try loadJSONL(root.appendingPathComponent("tests/fixtures/math-tasks.jsonl"))
        let tasksByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        if let filter = ProcessInfo.processInfo.environment["REBECCAI_MATH_LIVE_IDS"], !filter.isEmpty {
            let ids = Set(filter.split(separator: ",").map(String.init))
            routes = routes.filter { ids.contains($0.id) }
        }
        guard !routes.isEmpty, routes.count <= 30, tasksByID.count == 30 else {
            throw NSError(domain: "MathLiveProbe", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "invalid math routing/task corpus"] )
        }
        guard MathRuntime.discover() != nil else {
            throw NSError(domain: "MathLiveProbe", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "math runtime is unavailable"] )
        }

        let model = try RetryModel()
        let settings = ComparisonProfile.settings()
        FileHandle.standardError.write(Data("model=\(settings.name) context=\(settings.contextTokens)\n".utf8))
        let audit = LiveAudit()
        let toolRunner = ToolRunner(registry: .builtins, approver: LiveDeny(), audit: audit)
        var checkpoints: [Checkpoint] = []
        var failed: [String] = []

        for route in routes {
            guard let task = tasksByID[route.taskID] else {
                throw NSError(domain: "MathLiveProbe", code: 4,
                              userInfo: [NSLocalizedDescriptionKey: "missing task \(route.taskID)"] )
            }
            let log = LiveCallLog()
            let runner = LiveRunner(runner: toolRunner, log: log)
            let started = Date()
            var reply = "", errorText: String?
            do {
                let result = try await ToolLoop(model: model, runner: runner, registry: .builtins)
                    .run(text: route.request, history: ConversationHistory(), settings: settings,
                         context: ToolContext())
                reply = result.reply
            } catch {
                errorText = error.localizedDescription
            }
            let calls = await log.snapshot()
            let mathCalls = calls.filter { $0.name == "math" }
            var fields: [String: ToolValue] = [:]
            if case let .object(value)? = mathCalls.last?.result { fields = value }
            let operation = field(fields, "operation")
            let passed = errorText == nil && mathCalls.count == 1 && operation == task.operation
                && matches(task, fields)
            let checkpoint = Checkpoint(
                id: route.id, taskID: route.taskID, status: passed ? "pass" : "fail",
                operation: operation, mathStatus: field(fields, "status"),
                exact: field(fields, "exact"), expected: task.expectedExact,
                error: errorText ?? mathCalls.last?.error, calls: calls.map(\.name),
                arguments: mathCalls.last.flatMap { try? JSONEncoder().encode($0.arguments) }
                    .map { String(decoding: $0, as: UTF8.self) } ?? "",
                reply: reply, duration: Date().timeIntervalSince(started),
                requestID: UUID().uuidString
            )
            checkpoints.append(checkpoint)
            if !passed { failed.append(route.id) }
            let data = try JSONEncoder().encode(checkpoint)
            try data.write(to: checkpointDirectory.appendingPathComponent("\(route.id).json"), options: .atomic)
            FileHandle.standardError.write(Data("\(route.id) \(passed ? "PASS" : "FAIL")\n".utf8))
        }

        let profile: [String: Any] = [
            "model": settings.name,
            "contextTokens": settings.contextTokens,
            "topK": settings.topK ?? -1,
            "topP": settings.topP ?? -1,
            "thinking": settings.thinkingMode.rawValue,
            "temperature": settings.temperature,
            "numPredictAction": settings.numPredictAction,
        ]
        let report: [String: Any] = [
            "model": settings.name,
            "contextTokens": settings.contextTokens,
            "profile": profile,
            "pass": checkpoints.count - failed.count,
            "total": checkpoints.count,
            "failed": failed,
            "checkpoints": checkpoints.map { checkpoint -> [String: Any] in
                ["id": checkpoint.id, "taskID": checkpoint.taskID, "status": checkpoint.status,
                 "operation": checkpoint.operation ?? "", "mathStatus": checkpoint.mathStatus ?? "",
                 "exact": checkpoint.exact ?? "", "expected": checkpoint.expected ?? "",
                 "error": checkpoint.error ?? "", "calls": checkpoint.calls,
                 "arguments": checkpoint.arguments,
                 "duration": checkpoint.duration, "requestID": checkpoint.requestID]
            },
        ]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: reportURL, options: .atomic)
        print(String(decoding: data, as: UTF8.self))
        if !failed.isEmpty { exit(1) }
    }
}
