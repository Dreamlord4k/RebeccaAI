import Foundation
@testable import RebeccAICore

private actor MathApprovalCounter {
    private var value = 0
    func increment() { value += 1 }
    func count() -> Int { value }
}

private struct MathApprover: ToolApprover {
    let counter: MathApprovalCounter
    func approve(_ request: ApprovalRequest) async throws -> Bool {
        await counter.increment()
        return true
    }
}

private struct MathAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

private func objectFields(_ value: ToolValue) -> [String: ToolValue]? {
    guard case let .object(fields) = value else { return nil }
    return fields
}

func mathToolChecks() async -> [(String, Bool)] {
    guard MathRuntime.discover() != nil else {
        let required = ProcessInfo.processInfo.environment["REBECCAI_REQUIRE_MATH_RUNTIME"] == "1"
        return [("math tool runtime available (NOT TESTED)", !required)]
    }
    let registry = ToolRegistry([RegisteredTool(MathTool.self)])
    let counter = MathApprovalCounter()
    let runner = ToolRunner(registry: registry, approver: MathApprover(counter: counter), audit: MathAudit())
    var results: [(String, Bool)] = [
        ("math tool definition is valid and read-only",
         registry.diagnostics.isEmpty && registry.tools["math"] != nil && MathTool.definition.risk == .read),
        ("math tool is auto-registered",
         ToolRegistry.builtins.tools["math"] != nil),
    ]

    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("evaluate"),
            "expression": .string("sqrt(2)"),
        ], source: .llm)
        let fields = objectFields(value)
        let status = fields?["status"] == .string("exact")
        let exact = fields?["exact"] == .string("sqrt(2)")
        let approx = fields?["approx"].flatMap { value -> String? in
            if case let .string(text) = value { return text }; return nil
        }
        let message = fields?["message"].flatMap { value -> String? in
            if case let .string(text) = value { return text }; return nil
        }
        let markdown = fields?["markdown"].flatMap { value -> String? in
            if case let .string(text) = value { return text }; return nil
        }
        results.append(("math tool returns exact and approx",
                        status && exact && approx?.isEmpty == false && message?.contains("Точный") == true))
        results.append(("math tool returns Markdown with LaTeX",
                        markdown?.contains("$$") == true && markdown?.contains("\\sqrt{2}") == true))
    } catch {
        results.append(("math tool returns exact and approx", false))
    }
    results.append(("read tool did not request approval", await counter.count() == 0))

    do {
        _ = try await runner.invoke(name: "math", arguments: [
            "operation": .string("evaluate"), "expression": .string("1/0"),
        ], source: .llm)
        results.append(("math tool surfaces division by zero", false))
    } catch MathError.divisionByZero {
        results.append(("math tool surfaces division by zero", true))
    } catch {
        results.append(("math tool surfaces division by zero", false))
    }

    do {
        _ = try await runner.invoke(name: "math", arguments: [
            "operation": .string("inverse"), "expression": .string("[[1,2],[2,4]]"),
        ], source: .llm)
        results.append(("math tool surfaces singular matrix", false))
    } catch MathError.singularMatrix {
        results.append(("math tool surfaces singular matrix", true))
    } catch {
        results.append(("math tool surfaces singular matrix", false))
    }

    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("integral"), "expression": .string("exp(sin(x))"),
            "variables": .string("x"),
        ], source: .llm)
        let fields = objectFields(value)
        let status = fields?["status"] == .string("unevaluated")
        let message = fields?["message"].flatMap { value -> String? in
            if case let .string(text) = value { return text }; return nil
        }
        let exact = fields?["exact"].flatMap { value -> String? in
            if case let .string(text) = value { return text }; return nil
        }
        results.append(("unresolved math is not presented as a solution",
                        status && exact?.contains("Integral") == true && message?.contains("не решение") == true))
    } catch {
        results.append(("unresolved math is not presented as a solution", false))
    }

    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("simplify"), "expression": .string("(x^2 - 1)/(x - 1)"),
        ], source: .llm)
        let fields = objectFields(value)
        results.append(("math tool infers single-letter variables",
                        fields?["exact"] == .string("x + 1")))
    } catch {
        results.append(("math tool infers single-letter variables", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("solve"), "expression": .string("x^2 - 5*x + 6 = 0"),
        ], source: .llm)
        let fields = objectFields(value)
        let solutions = fields?["solutions"].flatMap { value -> [[String: ToolValue]]? in
            guard case let .array(items) = value else { return nil }
            return items.compactMap { item in
                guard case let .object(fields) = item else { return nil }
                return fields
            }
        }
        results.append(("math tool infers solve variables",
                        solutions?.count == 2 && solutions?.contains { $0["x"] == .string("2") } == true))
    } catch {
        results.append(("math tool infers solve variables", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("integral"), "expression": .string("integral x^2 from 0 to 3"),
        ], source: .llm)
        let fields = objectFields(value)
        results.append(("math tool accepts definite-integral phrase",
                        fields?["exact"] == .string("9")))
    } catch {
        results.append(("math tool accepts definite-integral phrase", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("integral"), "expression": .string("integrate sin(x)"),
        ], source: .llm)
        let fields = objectFields(value)
        results.append(("math tool strips operation wrapper",
                        fields?["exact"] == .string("-cos(x)")))
    } catch {
        results.append(("math tool strips operation wrapper", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("determinant"), "expression": .string("determinant([[1,2],[2,4]])"),
        ], source: .llm)
        let fields = objectFields(value)
        results.append(("math tool strips determinant wrapper",
                        fields?["exact"] == .string("0")))
    } catch {
        results.append(("math tool strips determinant wrapper", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("multiply"), "expression": .string("[[1,2],[3,4]] * [[5,6],[7,8]]"),
            "matrixA": .string("[[1,2],[3,4]]"), "matrixB": .string("[[5,6],[7,8]]"),
        ], source: .llm)
        let fields = objectFields(value)
        let matrix = fields?["matrix"].flatMap { value -> [[String]]? in
            guard case let .array(rows) = value else { return nil }
            return rows.compactMap { row in
                guard case let .array(values) = row else { return nil }
                return values.compactMap { item -> String? in
                    if case let .string(text) = item { return text }; return nil
                }
            }
        }
        results.append(("math tool accepts matrixA alias",
                        matrix == [["19", "22"], ["43", "50"]]))
    } catch {
        results.append(("math tool accepts matrixA alias", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("integral"), "expression": .string("0"),
            "integral": .string("x^2 0 3"),
        ], source: .llm)
        let fields = objectFields(value)
        results.append(("math tool accepts integral spec alias", fields?["exact"] == .string("9")))
    } catch {
        results.append(("math tool accepts integral spec alias", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("limit"), "expression": .string("sin(x)/x"),
            "variables": .string("x"), "limit": .string("0"),
        ], source: .llm)
        let fields = objectFields(value)
        results.append(("math tool accepts limit point alias", fields?["exact"] == .string("1")))
    } catch {
        results.append(("math tool accepts limit point alias", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("transpose"), "matrixA": .string("[[1, 2, 3], [4, 5, 6]]"),
        ], source: .llm)
        let fields = objectFields(value)
        let matrix = fields?["matrix"].flatMap { value -> [[String]]? in
            guard case let .array(rows) = value else { return nil }
            return rows.compactMap { row in
                guard case let .array(values) = row else { return nil }
                return values.compactMap { item -> String? in
                    if case let .string(text) = item { return text }; return nil
                }
            }
        }
        results.append(("math tool accepts matrixA for transpose",
                        matrix == [["1", "4"], ["2", "5"], ["3", "6"]]))
    } catch {
        results.append(("math tool accepts matrixA for transpose", false))
    }
    do {
        let value = try await runner.invoke(name: "math", arguments: [
            "operation": .string("solve"), "expression": .string("x + y = 1"),
            "variables": .array([.string("x")]),
        ], source: .llm)
        let fields = objectFields(value)
        results.append(("math tool normalizes variables array before validation",
                        fields?["status"] == .string("infinite-family")))
    } catch {
        results.append(("math tool normalizes variables array before validation", false))
    }
    do {
        let secondRunner = ToolRunner(registry: registry, approver: MathApprover(counter: counter), audit: MathAudit())
        async let first = runner.invoke(name: "math", arguments: [
            "operation": .string("simplify"), "expression": .string("sin(x)^2 + cos(x)^2"),
            "variables": .string("x"),
        ], source: .llm)
        async let second = secondRunner.invoke(name: "math", arguments: [
            "operation": .string("evaluate"), "expression": .string("sqrt(2)"),
        ], source: .llm)
        let (one, two) = try await (first, second)
        let statuses = [one, two].compactMap { value -> String? in
            guard case let .object(fields) = value, case let .string(status)? = fields["status"] else { return nil }
            return status
        }
        results.append(("math tool queues concurrent requests",
                        statuses.count == 2 && statuses.allSatisfy { $0 == "exact" }))
    } catch {
        results.append(("math tool queues concurrent requests", false))
    }
    do {
        let real = MathRuntime.discover()!
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rebeccai-math-queue-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let worker = directory.appendingPathComponent("worker.py")
        try """
        import json, sys, time
        request = json.load(sys.stdin)
        time.sleep(0.45)
        print(json.dumps({"requestID": request["requestID"], "status": "exact", "operation": request.get("operation"), "exact": "2"}))
        """.write(to: worker, atomically: true, encoding: .utf8)
        let fake = MathRuntime(python: real.python, worker: worker)
        let engine = MathToolEngine(runtime: fake)
        let parsed = try MathRequestParser.parse(MathRequest(operation: .evaluate, expression: "1 + 1"))
        let first = Task { try await engine.compute(parsed) }
        try await Task.sleep(nanoseconds: 100_000_000)
        let second = Task { try await engine.compute(parsed) }
        try await Task.sleep(nanoseconds: 100_000_000)
        second.cancel()
        let third = Task { try await engine.compute(parsed) }
        let firstResult = try await first.value
        let secondCancelled: Bool
        do { _ = try await second.value; secondCancelled = false }
        catch is CancellationError { secondCancelled = true }
        catch { secondCancelled = false }
        let thirdResult = try await third.value
        results.append(("math engine cancellation releases the queue",
                        firstResult.exact == "2" && secondCancelled && thirdResult.exact == "2"))
    } catch {
        results.append(("math engine cancellation releases the queue", false))
    }
    results.append(("math routing metadata selects the tool",
                    ToolPlan.names(for: "посчитай интеграл x^2", registry: registry) == ["math"]))
    results.append(("math tool rejects out-of-range order", {
        do {
            _ = try MathTool.definition.validate(["operation": .string("derivative"),
                                                  "expression": .string("x^2"),
                                                  "variables": .string("x"),
                                                  "order": .integer(9)])
            return false
        } catch { return true }
    }()))
    return results
}
