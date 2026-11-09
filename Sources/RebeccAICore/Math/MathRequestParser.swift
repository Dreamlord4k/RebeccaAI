import Foundation

public struct MathParsedRequest: Equatable, Sendable {
    public let request: MathRequest
    public let expression: MathAST?
    public let equations: [MathEquation]
    public let matrixB: MathAST?
    public let lower: MathAST?
    public let upper: MathAST?
    public let assumptions: [MathAssumption]
    public let precision: Int

    public init(request: MathRequest, expression: MathAST?, equations: [MathEquation],
                matrixB: MathAST?, lower: MathAST?, upper: MathAST?,
                assumptions: [MathAssumption], precision: Int) {
        self.request = request; self.expression = expression; self.equations = equations
        self.matrixB = matrixB; self.lower = lower; self.upper = upper
        self.assumptions = assumptions; self.precision = precision
    }
}

public enum MathRequestParser {
    public static func parse(_ request: MathRequest, limits: MathParserLimits = .init()) throws -> MathParsedRequest {
        let variables = try variables(request.variables, limits: limits)
        let variableSet = Set(variables)
        let assumptions = try assumptions(request.assumptions, variables: variableSet, limits: limits)
        let precision = request.precision ?? 30
        guard (1...limits.maxPrecision).contains(precision) else { throw MathError.invalidPrecision }
        guard request.expression.utf8.count <= limits.maxExpressionBytes else { throw MathError.expressionTooLong }
        guard !request.expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MathError.syntax("empty expression")
        }

        switch request.operation {
        case .solve:
            try reject(request.lower, "lower")
            try reject(request.upper, "upper")
            try reject(request.direction, "direction")
            try reject(request.order, "order")
            try reject(request.matrixB, "matrixB")
            guard !variables.isEmpty else { throw MathError.invalidOperationField("variables") }
            let equations = try MathParser.parseEquations(request.expression, variables: variableSet, limits: limits)
            guard equations.count <= limits.maxEquations else { throw MathError.tooManyEquations }
            return MathParsedRequest(request: request, expression: nil, equations: equations,
                                     matrixB: nil, lower: nil, upper: nil,
                                     assumptions: assumptions, precision: precision)

        case .derivative:
            try requireSingleVariable(variables)
            try reject(request.lower, "lower")
            try reject(request.upper, "upper")
            try reject(request.direction, "direction")
            try reject(request.matrixB, "matrixB")
            let order = request.order ?? 1
            guard (1...5).contains(order) else { throw MathError.invalidOrder }
            let expression = try MathParser.parseExpression(request.expression, variables: variableSet, limits: limits)
            return MathParsedRequest(request: request, expression: expression, equations: [],
                                     matrixB: nil, lower: nil, upper: nil,
                                     assumptions: assumptions, precision: precision)

        case .integral:
            try requireSingleVariable(variables)
            try reject(request.direction, "direction")
            try reject(request.order, "order")
            try reject(request.matrixB, "matrixB")
            guard (request.lower == nil) == (request.upper == nil) else {
                throw MathError.invalidOperationField("lower/upper")
            }
            let expression = try MathParser.parseExpression(request.expression, variables: variableSet, limits: limits)
            let lower = try request.lower.map { try MathParser.parseExpression($0, variables: variableSet, limits: limits) }
            let upper = try request.upper.map { try MathParser.parseExpression($0, variables: variableSet, limits: limits) }
            return MathParsedRequest(request: request, expression: expression, equations: [],
                                     matrixB: nil, lower: lower, upper: upper,
                                     assumptions: assumptions, precision: precision)

        case .limit:
            try requireSingleVariable(variables)
            try reject(request.lower, "lower")
            try reject(request.order, "order")
            try reject(request.matrixB, "matrixB")
            guard let point = request.upper else { throw MathError.invalidOperationField("upper") }
            let expression = try MathParser.parseExpression(request.expression, variables: variableSet, limits: limits)
            let upper = try MathParser.parseExpression(point, variables: variableSet, limits: limits)
            return MathParsedRequest(request: request, expression: expression, equations: [],
                                     matrixB: nil, lower: nil, upper: upper,
                                     assumptions: assumptions, precision: precision)

        case .determinant, .rank, .inverse, .multiply, .transpose:
            try reject(request.lower, "lower")
            try reject(request.upper, "upper")
            try reject(request.direction, "direction")
            try reject(request.order, "order")
            let expression = try MathParser.parseExpression(request.expression, variables: variableSet, limits: limits)
            guard case .matrix(let rows) = expression else { throw MathError.matrixShape }
            let matrixB: MathAST?
            if request.operation == .multiply {
                guard let source = request.matrixB else { throw MathError.invalidOperationField("matrixB") }
                matrixB = try MathParser.parseExpression(source, variables: variableSet, limits: limits)
                guard case .matrix(let second) = matrixB, rows[0].count == second.count else {
                    throw MathError.matrixShape
                }
            } else {
                try reject(request.matrixB, "matrixB")
                matrixB = nil
            }
            if request.operation == .determinant || request.operation == .inverse {
                guard rows.count == rows[0].count else { throw MathError.matrixShape }
            }
            return MathParsedRequest(request: request, expression: expression, equations: [],
                                     matrixB: matrixB, lower: nil, upper: nil,
                                     assumptions: assumptions, precision: precision)

        case .evaluate, .simplify, .factor, .expand:
            try reject(request.lower, "lower")
            try reject(request.upper, "upper")
            try reject(request.direction, "direction")
            try reject(request.order, "order")
            try reject(request.matrixB, "matrixB")
            let expression = try MathParser.parseExpression(request.expression, variables: variableSet, limits: limits)
            return MathParsedRequest(request: request, expression: expression, equations: [],
                                     matrixB: nil, lower: nil, upper: nil,
                                     assumptions: assumptions, precision: precision)
        }
    }

    private static func variables(_ raw: [String], limits: MathParserLimits) throws -> [String] {
        guard raw.count <= limits.maxVariables else { throw MathError.tooManyVariables }
        var result: [String] = []
        for item in raw {
            let name = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isIdentifier(name), name.count <= 32,
                  MathConstant(rawValue: name) == nil,
                  MathFunction(rawValue: name) == nil,
                  !result.contains(name) else {
                throw MathError.invalidOperationField("variables")
            }
            result.append(name)
        }
        return result
    }

    private static func assumptions(_ raw: [String], variables: Set<String>,
                                     limits: MathParserLimits) throws -> [MathAssumption] {
        guard raw.count <= limits.maxAssumptions else { throw MathError.invalidAssumption("too many") }
        var result: [MathAssumption] = []
        for item in raw {
            let parsed = try parseAssumption(item, variables: variables)
            try checkContradiction(parsed, against: result, raw: item)
            result.append(parsed)
        }
        return result
    }

    private static func parseAssumption(_ raw: String, variables: Set<String>) throws -> MathAssumption {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw MathError.invalidAssumption(raw) }
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "\t" })
        if parts.count == 2 {
            let symbol = String(parts[0]), property = String(parts[1]).lowercased()
            guard variables.contains(symbol) else { throw MathError.invalidAssumption(raw) }
            switch property {
            case "real": return .real(symbol)
            case "positive": return .positive(symbol)
            case "negative": return .negative(symbol)
            case "integer": return .integer(symbol)
            default: throw MathError.invalidAssumption(raw)
            }
        }
        let compact = text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\t", with: "")
        for op in [">=", "<=", "!=", ">", "<"] {
            guard let range = compact.range(of: op) else { continue }
            let symbol = String(compact[..<range.lowerBound])
            let value = String(compact[range.upperBound...])
            guard variables.contains(symbol), value == "0" else { throw MathError.invalidAssumption(raw) }
            switch op {
            case ">=": return .greaterOrEqualZero(symbol)
            case "<=": return .lessOrEqualZero(symbol)
            case "!=": return .notZero(symbol)
            case ">": return .greaterThanZero(symbol)
            default: return .lessThanZero(symbol)
            }
        }
        throw MathError.invalidAssumption(raw)
    }

    private static func checkContradiction(_ value: MathAssumption, against existing: [MathAssumption],
                                            raw: String) throws {
        let same = existing.filter { $0.symbol == value.symbol }
        func sign(_ assumption: MathAssumption) -> Int? {
            switch assumption {
            case .greaterThanZero, .positive: return 1
            case .greaterOrEqualZero: return 2
            case .lessThanZero, .negative: return -1
            case .lessOrEqualZero: return -2
            default: return nil
            }
        }
        if let new = sign(value) {
            for old in same {
                guard let oldSign = sign(old) else { continue }
                if (new > 0 && oldSign < 0) || (new < 0 && oldSign > 0) {
                    throw MathError.contradictoryAssumption(raw)
                }
            }
        }
        if case .notZero = value {
            // No supported assumption fixes the symbol at zero.
        }
    }

    private static func requireSingleVariable(_ variables: [String]) throws {
        guard variables.count == 1 else { throw MathError.invalidOperationField("variables") }
    }

    private static func reject<T>(_ value: T?, _ name: String) throws {
        if value != nil { throw MathError.invalidOperationField(name) }
    }

    private static func isIdentifier(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard let first = bytes.first, isLetter(first) else { return false }
        return bytes.dropFirst().allSatisfy { isLetter($0) || ($0 >= 48 && $0 <= 57) || $0 == 95 }
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
    }
}
