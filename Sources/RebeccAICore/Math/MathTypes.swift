import Foundation

public enum MathOperation: String, Codable, CaseIterable, Sendable {
    case evaluate, simplify, factor, expand, solve
    case derivative, integral, limit
    case determinant, rank, inverse, multiply, transpose
}

public enum MathDomain: String, Codable, CaseIterable, Sendable {
    case real, complex
}

public enum MathLimitDirection: String, Codable, CaseIterable, Sendable {
    case both, left, right
}

public enum MathConstant: String, Codable, CaseIterable, Sendable {
    case pi, e, oo
}

public enum MathFunction: String, Codable, CaseIterable, Sendable {
    case abs, sqrt, exp, log, ln, sin, cos, tan, asin, acos, atan
    case sinh, cosh, tanh, factorial
}

public struct MathRequest: Equatable, Sendable {
    public let requestID: UUID
    public let operation: MathOperation
    public let expression: String
    public let variables: [String]
    public let assumptions: [String]
    public let domain: MathDomain
    public let lower: String?
    public let upper: String?
    public let direction: MathLimitDirection?
    public let order: Int?
    public let matrixB: String?
    public let precision: Int?

    public init(requestID: UUID = UUID(), operation: MathOperation, expression: String,
                variables: [String] = [], assumptions: [String] = [], domain: MathDomain = .real,
                lower: String? = nil, upper: String? = nil,
                direction: MathLimitDirection? = nil, order: Int? = nil,
                matrixB: String? = nil, precision: Int? = nil) {
        self.requestID = requestID; self.operation = operation; self.expression = expression
        self.variables = variables; self.assumptions = assumptions; self.domain = domain
        self.lower = lower; self.upper = upper; self.direction = direction
        self.order = order; self.matrixB = matrixB; self.precision = precision
    }
}

public enum MathAssumption: Equatable, Sendable {
    case greaterThanZero(String)
    case greaterOrEqualZero(String)
    case lessThanZero(String)
    case lessOrEqualZero(String)
    case notZero(String)
    case real(String)
    case positive(String)
    case negative(String)
    case integer(String)

    public var symbol: String {
        switch self {
        case .greaterThanZero(let symbol), .greaterOrEqualZero(let symbol), .lessThanZero(let symbol),
             .lessOrEqualZero(let symbol), .notZero(let symbol), .real(let symbol),
             .positive(let symbol), .negative(let symbol), .integer(let symbol):
            return symbol
        }
    }
}

public enum MathError: Error, Equatable, Sendable, LocalizedError {
    case expressionTooLong
    case syntax(String)
    case astDepth
    case astNodes
    case integerDigits
    case numberTooLarge
    case exponentLimit
    case factorialLimit
    case matrixShape
    case matrixRectangular
    case unknownFunction(String)
    case unknownSymbol(String)
    case invalidAssumption(String)
    case contradictoryAssumption(String)
    case tooManyVariables
    case tooManyEquations
    case invalidOperationField(String)
    case invalidOrder
    case invalidPrecision
    case unavailable
    case workerFailed(String)
    case timeout
    case cancelled
    case outputTooLarge
    case divisionByZero
    case singularMatrix
    case noSolution
    case infiniteFamily
    case unevaluated
    case engineError(String)

    public var code: String {
        switch self {
        case .expressionTooLong: "expression-too-long"
        case .syntax: "syntax"
        case .astDepth: "ast-depth"
        case .astNodes: "ast-nodes"
        case .integerDigits: "integer-digits"
        case .numberTooLarge: "number-too-large"
        case .exponentLimit: "exponent-limit"
        case .factorialLimit: "factorial-limit"
        case .matrixShape: "matrix-shape"
        case .matrixRectangular: "matrix-rectangular"
        case .unknownFunction: "unknown-function"
        case .unknownSymbol: "unknown-symbol"
        case .invalidAssumption: "invalid-assumption"
        case .contradictoryAssumption: "contradictory-assumption"
        case .tooManyVariables: "too-many-variables"
        case .tooManyEquations: "too-many-equations"
        case .invalidOperationField: "invalid-operation-field"
        case .invalidOrder: "invalid-order"
        case .invalidPrecision: "invalid-precision"
        case .unavailable: "unavailable"
        case .workerFailed: "worker-failed"
        case .timeout: "timeout"
        case .cancelled: "cancelled"
        case .outputTooLarge: "output-too-large"
        case .divisionByZero: "division-by-zero"
        case .singularMatrix: "singular-matrix"
        case .noSolution: "no-solution"
        case .infiniteFamily: "infinite-family"
        case .unevaluated: "unevaluated"
        case .engineError: "engine-error"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .expressionTooLong: "The expression is too long."
        case .syntax(let detail): "Invalid expression syntax: \(detail)."
        case .astDepth: "The expression is nested too deeply."
        case .astNodes: "The expression has too many nodes."
        case .integerDigits: "An integer literal has too many digits."
        case .numberTooLarge: "The number is too large."
        case .exponentLimit: "The exponent is too large."
        case .factorialLimit: "The factorial argument is outside the allowed range."
        case .matrixShape: "The matrix is larger than 10 by 10."
        case .matrixRectangular: "The matrix must be rectangular."
        case .unknownFunction(let name): "Unsupported function: \(name)."
        case .unknownSymbol(let name): "Undeclared symbol: \(name)."
        case .invalidAssumption(let value): "Invalid assumption: \(value)."
        case .contradictoryAssumption(let value): "Contradictory assumption: \(value)."
        case .tooManyVariables: "Too many variables."
        case .tooManyEquations: "Too many equations."
        case .invalidOperationField(let field): "Field \(field) is not valid for this operation."
        case .invalidOrder: "The derivative order must be from 1 to 5."
        case .invalidPrecision: "The precision must be from 1 to 100."
        case .unavailable: "The math worker is unavailable."
        case .workerFailed(let detail): "The math worker failed: \(detail)."
        case .timeout: "The math calculation timed out."
        case .cancelled: "The math calculation was cancelled."
        case .outputTooLarge: "The math result is too large."
        case .divisionByZero: "Division by zero."
        case .singularMatrix: "The matrix is singular."
        case .noSolution: "The equation has no solution in the selected domain."
        case .infiniteFamily: "The equation has an infinite family of solutions."
        case .unevaluated: "The engine could not evaluate this expression."
        case .engineError(let detail): "Math engine error: \(detail)."
        }
    }
}
