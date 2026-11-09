import Foundation
import RebeccAICore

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
        ("math tool is not in builtins until R1/U9",
         ToolRegistry.builtins.tools["math"] == nil),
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
