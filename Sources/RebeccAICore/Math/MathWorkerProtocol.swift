import Foundation

public enum MathStatus: String, Codable, Equatable, Sendable {
    case exact, approx, conditions, noSolution = "no-solution"
    case infiniteFamily = "infinite-family", unevaluated, error, timeout, cancelled
}

public struct MathEngineInfo: Codable, Equatable, Sendable {
    public let name: String
    public let version: String
    public init(name: String, version: String) { self.name = name; self.version = version }
}

public struct MathWorkerResult: Codable, Equatable, Sendable {
    public let requestID: String
    public let status: MathStatus
    public let operation: MathOperation?
    public let normalized: String?
    public let exact: String?
    public let approx: String?
    public let latex: String?
    public let matrix: [[String]]?
    public let solutions: [[String: String]]?
    public let family: String?
    public let conditions: [String]
    public let warnings: [String]
    public let errorCode: String?
    public let errorMessage: String?
    public let engine: MathEngineInfo?
    public let elapsedMs: Int?

    public init(requestID: String, status: MathStatus, operation: MathOperation?,
                normalized: String? = nil, exact: String? = nil, approx: String? = nil,
                latex: String? = nil, matrix: [[String]]? = nil,
                solutions: [[String: String]]? = nil, family: String? = nil,
                conditions: [String] = [], warnings: [String] = [],
                errorCode: String? = nil, errorMessage: String? = nil,
                engine: MathEngineInfo? = nil, elapsedMs: Int? = nil) {
        self.requestID = requestID; self.status = status; self.operation = operation
        self.normalized = normalized; self.exact = exact; self.approx = approx
        self.latex = latex; self.matrix = matrix; self.solutions = solutions
        self.family = family; self.conditions = conditions; self.warnings = warnings
        self.errorCode = errorCode; self.errorMessage = errorMessage
        self.engine = engine; self.elapsedMs = elapsedMs
    }

    private enum CodingKeys: String, CodingKey {
        case requestID, status, operation, normalized, exact, approx, latex, matrix, solutions
        case family, conditions, warnings, errorCode, errorMessage, engine, elapsedMs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requestID = try container.decode(String.self, forKey: .requestID)
        status = try container.decode(MathStatus.self, forKey: .status)
        operation = try container.decodeIfPresent(MathOperation.self, forKey: .operation)
        normalized = try container.decodeIfPresent(String.self, forKey: .normalized)
        exact = try container.decodeIfPresent(String.self, forKey: .exact)
        approx = try container.decodeIfPresent(String.self, forKey: .approx)
        latex = try container.decodeIfPresent(String.self, forKey: .latex)
        matrix = try container.decodeIfPresent([[String]].self, forKey: .matrix)
        solutions = try container.decodeIfPresent([[String: String]].self, forKey: .solutions)
        family = try container.decodeIfPresent(String.self, forKey: .family)
        conditions = try container.decodeIfPresent([String].self, forKey: .conditions) ?? []
        warnings = try container.decodeIfPresent([String].self, forKey: .warnings) ?? []
        errorCode = try container.decodeIfPresent(String.self, forKey: .errorCode)
        errorMessage = try container.decodeIfPresent(String.self, forKey: .errorMessage)
        engine = try container.decodeIfPresent(MathEngineInfo.self, forKey: .engine)
        elapsedMs = try container.decodeIfPresent(Int.self, forKey: .elapsedMs)
    }
}

public protocol MathComputing: Sendable {
    func compute(_ request: MathParsedRequest) async throws -> MathWorkerResult
}

public struct MathService: Sendable {
    public let engine: any MathComputing
    public init(engine: any MathComputing) { self.engine = engine }

    public func calculate(_ request: MathRequest) async throws -> MathWorkerResult {
        try await engine.compute(try MathRequestParser.parse(request))
    }
}

extension MathAssumption: Encodable {
    private enum CodingKeys: String, CodingKey { case symbol, kind }

    public var kind: String {
        switch self {
        case .greaterThanZero: "greaterThanZero"
        case .greaterOrEqualZero: "greaterOrEqualZero"
        case .lessThanZero: "lessThanZero"
        case .lessOrEqualZero: "lessOrEqualZero"
        case .notZero: "notZero"
        case .real: "real"
        case .positive: "positive"
        case .negative: "negative"
        case .integer: "integer"
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(kind, forKey: .kind)
    }
}

struct MathWorkerRequest: Encodable {
    let requestID: String
    let operation: String
    let expression: MathAST?
    let equations: [MathEquation]
    let matrixB: MathAST?
    let lower: MathAST?
    let upper: MathAST?
    let variables: [String]
    let assumptions: [MathAssumption]
    let domain: String
    let direction: String?
    let order: Int?
    let precision: Int

    init(_ parsed: MathParsedRequest) {
        requestID = parsed.request.requestID.uuidString
        operation = parsed.request.operation.rawValue
        expression = parsed.expression
        equations = parsed.equations
        matrixB = parsed.matrixB
        lower = parsed.lower
        upper = parsed.upper
        variables = parsed.request.variables
        assumptions = parsed.assumptions
        domain = parsed.request.domain.rawValue
        direction = parsed.request.direction?.rawValue
        order = parsed.request.order
        precision = parsed.precision
    }
}
