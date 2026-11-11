import Foundation
import RebeccAICore

private struct MathTaskFixture: Decodable {
    let id: String
    let operation: String
    let expression: String
    let variables: [String]?
    let assumptions: [String]?
    let domain: String?
    let lower: String?
    let upper: String?
    let direction: String?
    let order: Int?
    let matrixB: String?
    let precision: Int?
    let expectedStatus: String?
    let expectedError: String?
    let kind: String?
}

private func mathFixtureURL(_ name: String) -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("tests/fixtures/\(name)")
}

private func loadMathFixtures(_ name: String) throws -> [MathTaskFixture] {
    let text = try String(contentsOf: mathFixtureURL(name), encoding: .utf8)
    return try text.split(whereSeparator: { $0.isNewline }).map {
        try JSONDecoder().decode(MathTaskFixture.self, from: Data($0.utf8))
    }
}

private func mathRequest(_ fixture: MathTaskFixture) -> MathRequest {
    MathRequest(
        operation: MathOperation(rawValue: fixture.operation)!,
        expression: fixture.expression,
        variables: fixture.variables ?? [],
        assumptions: fixture.assumptions ?? [],
        domain: MathDomain(rawValue: fixture.domain ?? "real") ?? .real,
        lower: fixture.lower, upper: fixture.upper,
        direction: fixture.direction.flatMap { MathLimitDirection(rawValue: $0) },
        order: fixture.order, matrixB: fixture.matrixB, precision: fixture.precision
    )
}

private func mathErrorCode(_ body: () throws -> Void) -> String? {
    do { try body(); return nil }
    catch let error as MathError { return error.code }
    catch { return "unexpected" }
}

private func mathBool(_ body: () throws -> Bool) -> Bool {
    (try? body()) ?? false
}

func mathParserChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    do {
        let tasks = try loadMathFixtures("math-tasks.jsonl")
        var parsed = 0
        for task in tasks {
            do {
                let request = mathRequest(task)
                let result = try MathRequestParser.parse(request)
                if result.request.operation == request.operation { parsed += 1 }
            } catch {
                results.append(("math task \(task.id) parses", false))
            }
        }
        results.append(("30 fixed math tasks parse", tasks.count == 30 && parsed == tasks.count))

        let hostile = try loadMathFixtures("math-hostile.jsonl")
        var rejected = 0
        for item in hostile {
            if item.kind == "division-by-zero" {
                // This case must reach the engine and return a typed arithmetic error,
                // not be rejected by the parser; MATH1.03 checks the engine result.
                let code = mathErrorCode { _ = try MathRequestParser.parse(mathRequest(item)) }
                if code == nil { rejected += 1 }
                else { results.append(("division by zero reaches engine", false)) }
            } else {
                let code = mathErrorCode { _ = try MathRequestParser.parse(mathRequest(item)) }
                if code == item.expectedError { rejected += 1 }
                else { results.append(("hostile \(item.id) rejects as \(item.expectedError ?? "?")", false)) }
            }
        }
        results.append(("21 hostile cases handled", hostile.count == 21 && rejected == hostile.count))
    } catch {
        results.append(("math fixtures load", false))
    }

    let variables: Set<String> = ["x", "y", "n", "a", "b"]
    let parse = { (source: String) in try MathParser.parseExpression(source, variables: variables) }
    results.append(("AST node and depth counts", mathBool {
        let ast = try parse("x + 1")
        return ast.nodeCount == 3 && ast.depth == 2 && ast.symbols == ["x"]
    }))
    results.append(("equation split", mathBool {
        let equations = try MathParser.parseEquations("x + y = 5; x - y = 1", variables: variables)
        return equations.count == 2
    }))
    results.append(("matrix parse", mathBool {
        let rows = try MathParser.parseMatrix("[[1, 2], [3, 4]]", variables: [])
        return rows.count == 2 && rows[0].count == 2
    }))
    results.append(("AST JSON keeps whitelist shape", mathBool {
        let ast = MathAST.add([.number("1"), .function(.sin, [.symbol("x")])])
        let data = try JSONEncoder().encode(ast)
        let text = String(decoding: data, as: UTF8.self)
        return text.contains("\"kind\":\"add\"") && text.contains("\"name\":\"sin\"")
    }))

    let limits: [(String, String, String)] = [
        ("oversized expression rejected", " " + String(repeating: "1", count: 4096), "expression-too-long"),
        ("deep parentheses rejected", String(repeating: "(", count: 33) + "x" + String(repeating: ")", count: 33), "ast-depth"),
        ("too many AST nodes rejected", Array(repeating: "1", count: 600).joined(separator: "+"), "ast-nodes"),
        ("201 digit literal rejected", String(repeating: "9", count: 201), "integer-digits"),
        ("large exponent rejected", "2^1001", "exponent-limit"),
        ("nested exponent rejected", "2^(2^1000)", "exponent-limit"),
        ("huge constant power rejected", "(10^1000)^1000", "number-too-large"),
        ("factorial bound rejected", "factorial(1001)", "factorial-limit"),
        ("unknown function rejected", "foo(x)", "unknown-function"),
        ("unknown symbol rejected", "evil + 1", "unknown-symbol"),
        ("python import syntax rejected", "__import__(\"os\")", "syntax"),
        ("attribute syntax rejected", "x.__class__", "syntax"),
        ("ragged matrix rejected", "[[1, 2], [3]]", "matrix-rectangular"),
        ("oversized matrix rejected", "[" + Array(repeating: "[" + Array(repeating: "1", count: 11).joined(separator: ",") + "]", count: 11).joined(separator: ",") + "]", "matrix-shape"),
    ]
    for (name, source, expected) in limits {
        let code = mathErrorCode { _ = try parse(source) }
        results.append((name, code == expected))
    }

    results.append(("invalid assumption rejected", {
        let request = MathRequest(operation: .evaluate, expression: "x + 1", variables: ["x"], assumptions: ["x=5"])
        return mathErrorCode { _ = try MathRequestParser.parse(request) } == "invalid-assumption"
    }()))
    results.append(("contradictory assumptions rejected", {
        let request = MathRequest(operation: .evaluate, expression: "x + 1", variables: ["x"], assumptions: ["x>0", "x<0"])
        return mathErrorCode { _ = try MathRequestParser.parse(request) } == "contradictory-assumption"
    }()))
    results.append(("reserved variable rejected", {
        let request = MathRequest(operation: .evaluate, expression: "x + 1", variables: ["e"])
        return mathErrorCode { _ = try MathRequestParser.parse(request) } == "invalid-operation-field"
    }()))
    results.append(("unused field rejected", {
        let request = MathRequest(operation: .derivative, expression: "x^2", variables: ["x"], lower: "0")
        return mathErrorCode { _ = try MathRequestParser.parse(request) } == "invalid-operation-field"
    }()))
    results.append(("matrix multiply requires matrixB", {
        let request = MathRequest(operation: .multiply, expression: "[[1,2],[3,4]]")
        return mathErrorCode { _ = try MathRequestParser.parse(request) } == "invalid-operation-field"
    }()))
    results.append(("matrix multiply dimensions", {
        let request = MathRequest(operation: .multiply, expression: "[[1,2],[3,4]]", matrixB: "[[1,2]]")
        return mathErrorCode { _ = try MathRequestParser.parse(request) } == "matrix-shape"
    }()))
    results.append(("valid assumptions accepted", {
        let request = MathRequest(operation: .simplify, expression: "sqrt(x)", variables: ["x"], assumptions: ["x>=0"])
        return (try? MathRequestParser.parse(request))?.assumptions == [.greaterOrEqualZero("x")]
    }()))
    results.append(("division by zero is not a parser rejection", {
        let request = MathRequest(operation: .evaluate, expression: "1/0")
        return (try? MathRequestParser.parse(request)) != nil
    }()))
    return results
}
