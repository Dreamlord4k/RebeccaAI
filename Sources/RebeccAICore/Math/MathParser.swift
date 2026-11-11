import Foundation

public struct MathParserLimits: Sendable {
    public var maxExpressionBytes = 4096
    public var maxASTDepth = 32
    public var maxASTNodes = 512
    public var maxIntegerDigits = 200
    public var maxLiteralExponent = 1000
    public var maxExponent = 1000
    public var maxFactorial = 1000
    public var maxMatrixDimension = 10
    public var maxResultLog10 = 1000.0
    public var maxParserRecursion = 64
    public var maxVariables = 8
    public var maxEquations = 8
    public var maxAssumptions = 8
    public var maxPrecision = 100
    public init() {}
}

public enum MathParser {
    public static func parseExpression(_ source: String, variables: Set<String> = [],
                                       limits: MathParserLimits = .init()) throws -> MathAST {
        guard source.utf8.count <= limits.maxExpressionBytes else { throw MathError.expressionTooLong }
        var lexer = MathLexer(source: source, limits: limits)
        let tokens = try lexer.tokens()
        var parser = MathParserEngine(tokens: tokens, variables: variables, limits: limits)
        let ast = try parser.parseSingle()
        try validate(ast, variables: variables, limits: limits)
        return ast
    }

    public static func parseEquations(_ source: String, variables: Set<String>,
                                      limits: MathParserLimits = .init()) throws -> [MathEquation] {
        guard source.utf8.count <= limits.maxExpressionBytes else { throw MathError.expressionTooLong }
        let parts = try splitTopLevel(source, separator: 59) // ';'
        guard !parts.isEmpty, parts.count <= limits.maxEquations else { throw MathError.tooManyEquations }
        return try parts.map { part in
            let sides = try splitEquation(part)
            return MathEquation(lhs: try parseExpression(sides.0, variables: variables, limits: limits),
                                rhs: try parseExpression(sides.1, variables: variables, limits: limits))
        }
    }

    public static func parseMatrix(_ source: String, variables: Set<String>,
                                   limits: MathParserLimits = .init()) throws -> [[MathAST]] {
        let ast = try parseExpression(source, variables: variables, limits: limits)
        guard case .matrix(let rows) = ast else { throw MathError.matrixShape }
        return rows
    }

    private static func splitTopLevel(_ source: String, separator: UInt8) throws -> [String] {
        let bytes = Array(source.utf8)
        var result: [String] = [], start = 0, round = 0, square = 0
        for (index, byte) in bytes.enumerated() {
            switch byte {
            case 40: round += 1
            case 41: round = max(0, round - 1)
            case 91: square += 1
            case 93: square = max(0, square - 1)
            case 59 where round == 0 && square == 0:
                result.append(String(decoding: bytes[start..<index], as: UTF8.self))
                start = index + 1
            default: break
            }
        }
        result.append(String(decoding: bytes[start..<bytes.count], as: UTF8.self))
        return result
    }

    private static func splitEquation(_ source: String) throws -> (String, String) {
        let bytes = Array(source.utf8)
        var round = 0, square = 0, equals: Int?
        for (index, byte) in bytes.enumerated() {
            switch byte {
            case 40: round += 1
            case 41: round = max(0, round - 1)
            case 91: square += 1
            case 93: square = max(0, square - 1)
            case 61 where round == 0 && square == 0: // '='
                guard equals == nil else { throw MathError.syntax("multiple equals signs") }
                equals = index
            default: break
            }
        }
        guard let equals else { throw MathError.syntax("missing equals sign") }
        let lhs = String(decoding: bytes[0..<equals], as: UTF8.self)
        let rhs = String(decoding: bytes[(equals + 1)..<bytes.count], as: UTF8.self)
        guard !lhs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !rhs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MathError.syntax("empty equation side")
        }
        return (lhs, rhs)
    }

    private static func validate(_ ast: MathAST, variables: Set<String>, limits: MathParserLimits) throws {
        guard ast.nodeCount <= limits.maxASTNodes else { throw MathError.astNodes }
        guard ast.depth <= limits.maxASTDepth else { throw MathError.astDepth }
        for symbol in ast.symbols where !variables.contains(symbol) {
            throw MathError.unknownSymbol(symbol)
        }
        try validateConstants(ast, limits: limits)
    }

    private static func validateConstants(_ ast: MathAST, limits: MathParserLimits) throws {
        let deferredSizeCheck: Bool
        switch ast {
        case .power, .function(.factorial, _): deferredSizeCheck = true
        default: deferredSizeCheck = false
        }
        if !deferredSizeCheck, let log = ast.constantLog10,
           log == .infinity || abs(log) > limits.maxResultLog10 {
            throw MathError.numberTooLarge
        }
        switch ast {
        case .number, .symbol, .constant:
            return
        case .negate(let value):
            try validateConstants(value, limits: limits)
        case .add(let values), .multiply(let values):
            for value in values { try validateConstants(value, limits: limits) }
        case .subtract(let lhs, let rhs), .divide(let lhs, let rhs):
            try validateConstants(lhs, limits: limits)
            try validateConstants(rhs, limits: limits)
        case .power(let base, let exponent):
            if let value = exponent.constantDouble {
                guard value.isFinite, abs(value) <= Double(limits.maxExponent) else { throw MathError.exponentLimit }
            }
            if let baseLog = base.constantLog10, let exponentValue = exponent.constantDouble,
               exponentValue.isFinite, abs(baseLog * exponentValue) > limits.maxResultLog10 {
                throw MathError.numberTooLarge
            }
            if let log = ast.constantLog10, log == .infinity || abs(log) > limits.maxResultLog10 {
                throw MathError.numberTooLarge
            }
            try validateConstants(base, limits: limits)
            try validateConstants(exponent, limits: limits)
        case .function(let function, let args):
            if function == .factorial {
                guard args.count == 1, let value = args[0].constantDouble,
                      value.isFinite, value >= 0, value.rounded() == value,
                      value <= Double(limits.maxFactorial) else { throw MathError.factorialLimit }
                if let log = ast.constantLog10, log == .infinity || abs(log) > limits.maxResultLog10 {
                    throw MathError.numberTooLarge
                }
            }
            for arg in args { try validateConstants(arg, limits: limits) }
        case .matrix(let rows):
            guard !rows.isEmpty, !rows[0].isEmpty,
                  rows.count <= limits.maxMatrixDimension,
                  rows.allSatisfy({ $0.count == rows[0].count && $0.count <= limits.maxMatrixDimension }) else {
                if !rows.isEmpty, rows.contains(where: { $0.count != rows[0].count }) {
                    throw MathError.matrixRectangular
                }
                throw MathError.matrixShape
            }
            for row in rows {
                for value in row { try validateConstants(value, limits: limits) }
            }
        }
    }
}

private enum MathToken: Equatable {
    case number(String)
    case identifier(String)
    case plus, minus, star, slash, caret, lparen, rparen
    case lbracket, rbracket, comma, equal, semicolon, end
}

private struct MathLexer {
    let bytes: [UInt8]
    let limits: MathParserLimits
    var index = 0

    init(source: String, limits: MathParserLimits) {
        self.bytes = Array(source.utf8)
        self.limits = limits
    }

    mutating func tokens() throws -> [MathToken] {
        var result: [MathToken] = []
        while index < bytes.count {
            let byte = bytes[index]
            if isSpace(byte) { index += 1; continue }
            if isDigit(byte) || (byte == 46 && index + 1 < bytes.count && isDigit(bytes[index + 1])) {
                result.append(.number(try number()))
                continue
            }
            if isLetter(byte) {
                result.append(.identifier(identifier()))
                continue
            }
            index += 1
            switch byte {
            case 43: result.append(.plus)
            case 45: result.append(.minus)
            case 42: result.append(.star)
            case 47: result.append(.slash)
            case 94: result.append(.caret)
            case 40: result.append(.lparen)
            case 41: result.append(.rparen)
            case 91: result.append(.lbracket)
            case 93: result.append(.rbracket)
            case 44: result.append(.comma)
            case 61: result.append(.equal)
            case 59: result.append(.semicolon)
            default: throw MathError.syntax("unexpected character")
            }
        }
        result.append(.end)
        return result
    }

    private mutating func number() throws -> String {
        let start = index
        var digits = 0
        while index < bytes.count, isDigit(bytes[index]) { index += 1; digits += 1 }
        if index < bytes.count, bytes[index] == 46 {
            index += 1
            while index < bytes.count, isDigit(bytes[index]) { index += 1; digits += 1 }
        }
        if index < bytes.count, bytes[index] == 101 || bytes[index] == 69 { // e/E
            let exponentStart = index
            index += 1
            if index < bytes.count, bytes[index] == 43 || bytes[index] == 45 { index += 1 }
            let digitStart = index
            while index < bytes.count, isDigit(bytes[index]) { index += 1 }
            guard index > digitStart else { index = exponentStart; return String(decoding: bytes[start..<index], as: UTF8.self) }
            let exponentText = String(decoding: bytes[(exponentStart + 1)..<index], as: UTF8.self)
            guard let exponent = Int(exponentText), abs(exponent) <= limits.maxLiteralExponent else {
                throw MathError.numberTooLarge
            }
        }
        guard digits <= limits.maxIntegerDigits else { throw MathError.integerDigits }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    private mutating func identifier() -> String {
        let start = index
        while index < bytes.count, isLetter(bytes[index]) || isDigit(bytes[index]) || bytes[index] == 95 {
            index += 1
        }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    private func isSpace(_ byte: UInt8) -> Bool {
        byte == 32 || byte == 9 || byte == 10 || byte == 13
    }
    private func isDigit(_ byte: UInt8) -> Bool { byte >= 48 && byte <= 57 }
    private func isLetter(_ byte: UInt8) -> Bool {
        (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
    }
}

private struct MathParserEngine {
    let tokens: [MathToken]
    let variables: Set<String>
    let limits: MathParserLimits
    var index = 0
    var recursion = 0
    var nesting = 0

    init(tokens: [MathToken], variables: Set<String>, limits: MathParserLimits) {
        self.tokens = tokens; self.variables = variables; self.limits = limits
    }

    mutating func parseSingle() throws -> MathAST {
        let value = try parseAdd()
        guard peek == .end else { throw MathError.syntax("unexpected token") }
        return value
    }

    private var peek: MathToken { tokens[min(index, tokens.count - 1)] }
    @discardableResult private mutating func advance() -> MathToken {
        let token = peek
        if index < tokens.count - 1 { index += 1 }
        return token
    }
    private mutating func expect(_ expected: MathToken) throws {
        guard peek == expected else { throw MathError.syntax("unexpected token") }
        advance()
    }
    private mutating func enter() throws {
        recursion += 1
        if recursion > limits.maxParserRecursion { throw MathError.astDepth }
    }
    private mutating func leave() { recursion -= 1 }
    private mutating func enterNesting() throws {
        nesting += 1
        if nesting > limits.maxASTDepth { throw MathError.astDepth }
    }
    private mutating func leaveNesting() { nesting -= 1 }

    private mutating func parseAdd() throws -> MathAST {
        var value = try parseMul()
        while peek == .plus || peek == .minus {
            let isPlus = peek == .plus
            advance()
            let rhs = try parseMul()
            if isPlus {
                if case .add(let values) = value { value = .add(values + [rhs]) }
                else { value = .add([value, rhs]) }
            } else {
                value = .subtract(value, rhs)
            }
        }
        return value
    }

    private mutating func parseMul() throws -> MathAST {
        var value = try parseUnary()
        while peek == .star || peek == .slash {
            let isMultiply = peek == .star
            advance()
            let rhs = try parseUnary()
            if isMultiply {
                if case .multiply(let values) = value { value = .multiply(values + [rhs]) }
                else { value = .multiply([value, rhs]) }
            } else {
                value = .divide(value, rhs)
            }
        }
        return value
    }

    private mutating func parseUnary() throws -> MathAST {
        try enter(); defer { leave() }
        if peek == .plus { advance(); return try parseUnary() }
        if peek == .minus { advance(); return .negate(try parseUnary()) }
        return try parsePower()
    }

    private mutating func parsePower() throws -> MathAST {
        try enter(); defer { leave() }
        let base = try parsePrimary()
        guard peek == .caret else { return base }
        advance()
        return .power(base, try parseUnary())
    }

    private mutating func parsePrimary() throws -> MathAST {
        try enter(); defer { leave() }
        let token = advance()
        switch token {
        case .number(let literal):
            return .number(literal)
        case .identifier(let name):
            if peek == .lparen { return try parseFunction(name) }
            if let constant = MathConstant(rawValue: name) { return .constant(constant) }
            if variables.contains(name) { return .symbol(name) }
            if MathFunction(rawValue: name) != nil { throw MathError.unknownFunction(name) }
            throw MathError.unknownSymbol(name)
        case .lparen:
            try enterNesting(); defer { leaveNesting() }
            let value = try parseAdd()
            try expect(.rparen)
            return value
        case .lbracket:
            return try parseMatrix()
        default:
            throw MathError.syntax("expected a value")
        }
    }

    private mutating func parseFunction(_ name: String) throws -> MathAST {
        guard let function = MathFunction(rawValue: name) else { throw MathError.unknownFunction(name) }
        try enterNesting(); defer { leaveNesting() }
        try expect(.lparen)
        var args: [MathAST] = []
        if peek != .rparen {
            repeat {
                args.append(try parseAdd())
                if peek == .comma { advance() } else { break }
            } while true
        }
        try expect(.rparen)
        let allowed = function == .log ? (1...2) : (1...1)
        guard allowed.contains(args.count) else { throw MathError.unknownFunction(name) }
        return .function(function, args)
    }

    private mutating func parseMatrix() throws -> MathAST {
        try enterNesting(); defer { leaveNesting() }
        var rows: [[MathAST]] = []
        guard peek != .rbracket else { throw MathError.matrixShape }
        repeat {
            try expect(.lbracket)
            var row: [MathAST] = []
            guard peek != .rbracket else { throw MathError.matrixShape }
            repeat {
                row.append(try parseAdd())
                if peek == .comma { advance() } else { break }
            } while true
            try expect(.rbracket)
            guard row.count <= limits.maxMatrixDimension else { throw MathError.matrixShape }
            rows.append(row)
            guard rows.count <= limits.maxMatrixDimension else { throw MathError.matrixShape }
            if peek == .comma { advance() } else { break }
        } while true
        try expect(.rbracket)
        guard let first = rows.first, rows.allSatisfy({ $0.count == first.count }) else {
            throw MathError.matrixRectangular
        }
        return .matrix(rows)
    }
}
