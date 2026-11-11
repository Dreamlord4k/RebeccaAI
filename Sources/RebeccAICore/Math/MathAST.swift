import Foundation

public indirect enum MathAST: Equatable, Sendable {
    case number(String)
    case symbol(String)
    case constant(MathConstant)
    case negate(MathAST)
    case add([MathAST])
    case subtract(MathAST, MathAST)
    case multiply([MathAST])
    case divide(MathAST, MathAST)
    case power(MathAST, MathAST)
    case function(MathFunction, [MathAST])
    case matrix([[MathAST]])

    public var nodeCount: Int {
        switch self {
        case .number, .symbol, .constant: return 1
        case .negate(let value): return 1 + value.nodeCount
        case .add(let values), .multiply(let values): return 1 + values.reduce(0) { $0 + $1.nodeCount }
        case .subtract(let lhs, let rhs), .divide(let lhs, let rhs): return 1 + lhs.nodeCount + rhs.nodeCount
        case .power(let base, let exponent): return 1 + base.nodeCount + exponent.nodeCount
        case .function(_, let args): return 1 + args.reduce(0) { $0 + $1.nodeCount }
        case .matrix(let rows): return 1 + rows.reduce(0) { $0 + $1.reduce(0) { $0 + $1.nodeCount } }
        }
    }

    public var depth: Int {
        switch self {
        case .number, .symbol, .constant: return 1
        case .negate(let value): return 1 + value.depth
        case .add(let values), .multiply(let values): return 1 + (values.map(\.depth).max() ?? 0)
        case .subtract(let lhs, let rhs), .divide(let lhs, let rhs): return 1 + max(lhs.depth, rhs.depth)
        case .power(let base, let exponent): return 1 + max(base.depth, exponent.depth)
        case .function(_, let args): return 1 + (args.map(\.depth).max() ?? 0)
        case .matrix(let rows): return 1 + (rows.flatMap { $0 }.map(\.depth).max() ?? 0)
        }
    }

    public var symbols: Set<String> {
        switch self {
        case .number, .constant: return []
        case .symbol(let name): return [name]
        case .negate(let value): return value.symbols
        case .add(let values), .multiply(let values): return values.reduce(into: Set<String>()) { $0.formUnion($1.symbols) }
        case .subtract(let lhs, let rhs), .divide(let lhs, let rhs): return lhs.symbols.union(rhs.symbols)
        case .power(let base, let exponent): return base.symbols.union(exponent.symbols)
        case .function(_, let args): return args.reduce(into: Set<String>()) { $0.formUnion($1.symbols) }
        case .matrix(let rows): return rows.flatMap { $0 }.reduce(into: Set<String>()) { $0.formUnion($1.symbols) }
        }
    }

    /// Numeric value of a constant-only subtree. `nil` means the subtree is symbolic
    /// or cannot be represented as a finite Double.
    public var constantDouble: Double? {
        switch self {
        case .number(let literal): return Double(literal)
        case .symbol: return nil
        case .constant(.pi): return Double.pi
        case .constant(.e): return M_E
        case .constant(.oo): return .infinity
        case .negate(let value): return value.constantDouble.map(-)
        case .add(let values):
            var result = 0.0
            for value in values {
                guard let item = value.constantDouble else { return nil }
                result += item
            }
            return result
        case .subtract(let lhs, let rhs):
            guard let left = lhs.constantDouble, let right = rhs.constantDouble else { return nil }
            return left - right
        case .multiply(let values):
            var result = 1.0
            for value in values {
                guard let item = value.constantDouble else { return nil }
                result *= item
            }
            return result
        case .divide(let lhs, let rhs):
            guard let left = lhs.constantDouble, let right = rhs.constantDouble, right != 0 else { return nil }
            return left / right
        case .power(let base, let exponent):
            guard let left = base.constantDouble, let right = exponent.constantDouble else { return nil }
            return pow(left, right)
        case .function(let function, let args):
            guard let value = args.first?.constantDouble else { return nil }
            switch function {
            case .abs: return abs(value)
            case .sqrt: return value >= 0 ? sqrt(value) : nil
            case .exp: return exp(value)
            case .log, .ln: return value > 0 ? log(value) : nil
            case .sin: return sin(value)
            case .cos: return cos(value)
            case .tan: return tan(value)
            case .asin: return abs(value) <= 1 ? asin(value) : nil
            case .acos: return abs(value) <= 1 ? acos(value) : nil
            case .atan: return atan(value)
            case .sinh: return sinh(value)
            case .cosh: return cosh(value)
            case .tanh: return tanh(value)
            case .factorial: return nil
            }
        case .matrix: return nil
        }
    }

    /// log10 of the absolute numeric value, including literals and powers whose
    /// Double value overflows. Used to reject a small AST that would produce a
    /// huge result before the worker starts.
    public var constantLog10: Double? {
        switch self {
        case .number(let literal):
            return Self.numberLog10(literal)
        case .symbol:
            return nil
        case .constant(.pi):
            return log10(Double.pi)
        case .constant(.e):
            return log10(M_E)
        case .constant(.oo):
            return .infinity
        case .negate(let value):
            return value.constantLog10
        case .add(let values):
            let logs = values.compactMap(\.constantLog10)
            guard logs.count == values.count, let maximum = logs.max() else { return finiteLog10 }
            return maximum + log10(Double(logs.count))
        case .subtract(let lhs, let rhs):
            guard let left = lhs.constantLog10, let right = rhs.constantLog10 else { return finiteLog10 }
            return max(left, right) + log10(2)
        case .multiply(let values):
            let logs = values.compactMap(\.constantLog10)
            guard logs.count == values.count else { return finiteLog10 }
            return logs.reduce(0, +)
        case .divide(let lhs, let rhs):
            guard let left = lhs.constantLog10, let right = rhs.constantLog10 else { return finiteLog10 }
            return left - right
        case .power(let base, let exponent):
            guard let baseLog = base.constantLog10 else { return finiteLog10 }
            if let exponentValue = exponent.constantDouble, exponentValue.isFinite {
                return baseLog * exponentValue
            }
            if let exponentLog = exponent.constantLog10 {
                // The exponent itself is a constant. 10^exponentLog above 10^6
                // makes even a modest base astronomically large.
                if exponentLog > 6, baseLog != 0 { return .infinity }
                return baseLog * pow(10, exponentLog)
            }
            return nil
        case .function(.abs, let args):
            return args.first?.constantLog10
        case .function(.sqrt, let args):
            return args.first?.constantLog10.map { $0 / 2 }
        case .function(.exp, let args):
            guard let log = args.first?.constantLog10 else { return finiteLog10 }
            if log > 6 { return .infinity }
            return pow(10, log) * log10(M_E)
        case .function(.factorial, let args):
            guard let value = args.first?.constantDouble, value.isFinite,
                  value >= 0, value <= 1000 else { return .infinity }
            var result = 0.0
            var factor = 2.0
            while factor <= value { result += log10(factor); factor += 1 }
            return result
        case .function, .matrix:
            return finiteLog10
        }
    }

    private var finiteLog10: Double? {
        guard let value = constantDouble, value.isFinite, value != 0 else { return nil }
        return log10(abs(value))
    }

    private static func numberLog10(_ literal: String) -> Double? {
        let lower = literal.lowercased()
        let parts = lower.split(separator: "e", maxSplits: 1, omittingEmptySubsequences: false)
        guard let mantissa = Double(parts[0]), mantissa != 0 else { return nil }
        let exponent = parts.count == 2 ? Double(parts[1]) ?? 0 : 0
        return log10(abs(mantissa)) + exponent
    }
}

public struct MathEquation: Equatable, Sendable, Encodable {
    public let lhs: MathAST
    public let rhs: MathAST
    public init(lhs: MathAST, rhs: MathAST) { self.lhs = lhs; self.rhs = rhs }
}

extension MathAST: Encodable {
    private enum CodingKeys: String, CodingKey {
        case kind, value, name, arg, args, left, right, base, exponent, rows
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .number(let value):
            try container.encode("number", forKey: .kind)
            try container.encode(value, forKey: .value)
        case .symbol(let name):
            try container.encode("symbol", forKey: .kind)
            try container.encode(name, forKey: .name)
        case .constant(let value):
            try container.encode("constant", forKey: .kind)
            try container.encode(value.rawValue, forKey: .name)
        case .negate(let value):
            try container.encode("negate", forKey: .kind)
            try container.encode(value, forKey: .arg)
        case .add(let values):
            try container.encode("add", forKey: .kind)
            try container.encode(values, forKey: .args)
        case .subtract(let lhs, let rhs):
            try container.encode("subtract", forKey: .kind)
            try container.encode(lhs, forKey: .left)
            try container.encode(rhs, forKey: .right)
        case .multiply(let values):
            try container.encode("multiply", forKey: .kind)
            try container.encode(values, forKey: .args)
        case .divide(let lhs, let rhs):
            try container.encode("divide", forKey: .kind)
            try container.encode(lhs, forKey: .left)
            try container.encode(rhs, forKey: .right)
        case .power(let base, let exponent):
            try container.encode("power", forKey: .kind)
            try container.encode(base, forKey: .base)
            try container.encode(exponent, forKey: .exponent)
        case .function(let function, let args):
            try container.encode("function", forKey: .kind)
            try container.encode(function.rawValue, forKey: .name)
            try container.encode(args, forKey: .args)
        case .matrix(let rows):
            try container.encode("matrix", forKey: .kind)
            try container.encode(rows, forKey: .rows)
        }
    }
}
