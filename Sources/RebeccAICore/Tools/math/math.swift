// rebeccai-tool: MathTool
import Foundation

public enum MathTool: Tool {
    public static let definition = ToolDefinition(
        name: "math",
        description: "Compute verified symbolic or numeric math with a local SymPy worker. "
            + "Use ASCII syntax: numbers, + - * / ^, parentheses, functions abs/sqrt/exp/log/ln/sin/cos/tan/asin/acos/atan/sinh/cosh/tanh/factorial, "
            + "constants pi/e/oo. Separate equations with ';'; write matrices as [[1,2],[3,4]]. "
            + "Put only the raw expression, equation or matrix in expression; choose operation separately. "
            + "Do not write determinant(...), diff(...), solve(...), integrate(...) or det(...) in expression. "
            + "Examples: operation=evaluate expression=sqrt(144) + 3^3; operation=derivative expression=x^2 + 1 variables=x; "
            + "operation=integral expression=x^2 lower=0 upper=3; operation=limit expression=1/x variables=x upper=0 direction=right; "
            + "operation=determinant expression=[[1,2],[3,4]]. For a definite integral put only the integrand in expression. "
            + "The library returns the exact/approximate answer; a model explanation is not a proof.",
        fields: [
            ToolField(name: "operation", description: "Math operation; expression stays raw and unwrapped.", type: .string,
                      allowedValues: MathOperation.allCases.map { $0.rawValue }),
            ToolField(name: "expression", description: "Raw ASCII expression, equation(s) split by ';', or matrix; no function wrapper.", type: .string,
                      required: false, maxLength: 4096),
            ToolField(name: "variables", description: "Optional comma-separated string of symbols, never an array; single letters are inferred.",
                      type: .string, required: false, maxLength: 200),
            ToolField(name: "assumptions", description: "Semicolon-separated assumptions, for example x>0;y real.",
                      type: .string, required: false, maxLength: 500),
            ToolField(name: "domain", description: "Solution domain for equations.", type: .string,
                      required: false, allowedValues: MathDomain.allCases.map { $0.rawValue }),
            ToolField(name: "lower", description: "Lower integral bound, or omit for an indefinite integral.",
                      type: .string, required: false, maxLength: 4096),
            ToolField(name: "upper", description: "Upper integral bound or the limit point.", type: .string,
                      required: false, maxLength: 4096),
            ToolField(name: "point", description: "Limit point alias when upper is not used.", type: .string,
                      required: false, maxLength: 4096),
            ToolField(name: "integral", description: "Optional integral spec (body lower upper); lower/upper are preferred.", type: .string,
                      required: false, maxLength: 4096),
            ToolField(name: "limit", description: "Limit point alias when upper is not used.", type: .string,
                      required: false, maxLength: 4096),
            ToolField(name: "direction", description: "Limit direction: both, left or right.", type: .string,
                      required: false, allowedValues: MathLimitDirection.allCases.map { $0.rawValue }),
            ToolField(name: "order", description: "Derivative order, 1 to 5.", type: .integer,
                      required: false, minimum: 1, maximum: 5),
            ToolField(name: "matrixA", description: "First matrix alias for any matrix operation; expression is preferred.", type: .string,
                      required: false, maxLength: 4096),
            ToolField(name: "matrixB", description: "Second matrix for multiply; first matrix stays in expression.", type: .string,
                      required: false, maxLength: 4096),
            ToolField(name: "precision", description: "Approximation precision in significant digits, 1 to 100.",
                      type: .integer, required: false, minimum: 1, maximum: 100),
        ],
        risk: .read, selectionGroup: .math,
        routingKeywords: ["матем", "вычисл", "посчита", "сколько будет", "упрости", "факториз",
                          "разложи", "реши", "производн", "интеграл", "предел", "матриц",
                          "определител", "ранг", "обратн"],
        routingTargetNouns: ["уравнен", "матриц", "интеграл", "производн"],
        ui: ToolUI(title: "Вычислить", fieldLabels: [
            "operation": "Операция", "expression": "Выражение", "variables": "Переменные",
            "assumptions": "Условия", "domain": "Область", "lower": "Нижняя граница",
            "upper": "Верхняя граница / точка", "point": "Точка предела", "integral": "Интеграл", "limit": "Точка предела", "direction": "Направление",
            "order": "Порядок производной", "matrixA": "Первая матрица", "matrixB": "Вторая матрица", "precision": "Точность",
        ])
    )

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        let normalized = ToolArguments(normalize(arguments: arguments.values))
        let request = try makeRequest(normalized)
        let parsed = try MathRequestParser.parse(request)
        let result = try await MathToolEngine.shared.compute(parsed)
        try throwIfFailed(result)
        return toolValue(result)
    }

    public static func normalize(arguments: [String: ToolValue]) -> [String: ToolValue] {
        var values = arguments
        if case let .array(items)? = values["variables"] {
            values["variables"] = .string(items.compactMap { item -> String? in
                guard case let .string(value) = item else { return nil }
                return value
            }.joined(separator: ","))
        }
        if case let .array(items)? = values["assumptions"] {
            values["assumptions"] = .string(items.compactMap { item -> String? in
                guard case let .string(value) = item else { return nil }
                return value
            }.joined(separator: ";"))
        }
        guard case let .string(operationName)? = values["operation"],
              let operation = MathOperation(rawValue: operationName) else { return values }
        let matrixOperations: Set<MathOperation> = [.determinant, .rank, .inverse, .multiply, .transpose]
        var expression = string(values, "expression") ?? ""
        if operation == .multiply, let matrixA = string(values, "matrixA") {
            expression = matrixA
        } else if matrixOperations.contains(operation), expression.isEmpty,
                  let matrixA = string(values, "matrixA") {
            expression = matrixA
        }
        if operation == .integral, string(values, "lower") == nil, string(values, "upper") == nil {
            let spec = string(values, "integral") ?? expression
            if let parsed = integralPhrase(spec) ?? integralSpec(spec) {
                expression = parsed.body
                values["lower"] = .string(parsed.lower)
                values["upper"] = .string(parsed.upper)
            } else {
                expression = normalizedExpression(expression, operation: operation)
            }
        } else {
            expression = normalizedExpression(expression, operation: operation)
        }
        if operation == .limit, string(values, "upper") == nil,
           let point = string(values, "point") ?? string(values, "limit") {
            values["upper"] = .string(point)
        }
        if !expression.isEmpty { values["expression"] = .string(expression) }
        return values
    }

    private static func makeRequest(_ arguments: ToolArguments) throws -> MathRequest {
        let values = arguments.values
        guard let operationName = string(values, "operation"),
              let operation = MathOperation(rawValue: operationName) else {
            throw MathError.invalidOperationField("operation")
        }
        guard let expression = string(values, "expression"), !expression.isEmpty else {
            throw MathError.invalidOperationField("expression")
        }
        let declared = (string(values, "variables") ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let variables = inferredVariables(in: expression, declared: declared)
        let assumptions = (string(values, "assumptions") ?? "")
            .split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let domain = MathDomain(rawValue: string(values, "domain") ?? MathDomain.real.rawValue) ?? .real
        let direction = string(values, "direction").flatMap { MathLimitDirection(rawValue: $0) }
        return MathRequest(
            operation: operation, expression: expression,
            variables: variables, assumptions: assumptions, domain: domain,
            lower: string(values, "lower"), upper: string(values, "upper"),
            direction: direction, order: integer(values, "order"),
            matrixB: string(values, "matrixB"), precision: integer(values, "precision")
        )
    }

    private static func normalizedExpression(_ raw: String, operation: MathOperation) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let aliases: [String]
        switch operation {
        case .evaluate: aliases = ["evaluate"]
        case .simplify: aliases = ["simplify"]
        case .factor: aliases = ["factor"]
        case .expand: aliases = ["expand"]
        case .solve: aliases = ["solve"]
        case .derivative: aliases = ["diff", "derivative"]
        case .integral: aliases = ["integral", "integrate"]
        case .limit: aliases = ["limit"]
        case .determinant: aliases = ["determinant", "det"]
        case .rank: aliases = ["rank"]
        case .inverse: aliases = ["inverse", "inv"]
        case .multiply: aliases = ["multiply"]
        case .transpose: aliases = ["transpose"]
        }
        let lowercased = text.lowercased()
        for alias in aliases {
            if lowercased.hasPrefix(alias + "("), text.hasSuffix(")") {
                let inner = String(text.dropFirst(alias.count + 1).dropLast())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if inner.hasPrefix("[[") || !inner.contains(",") { return inner }
            }
            if lowercased.hasPrefix(alias + " ") {
                return String(text.dropFirst(alias.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }

    private static func integralSpec(_ text: String) -> (body: String, lower: String, upper: String)? {
        let pattern = #"^(.+?)\s+(-?[0-9]+(?:\.[0-9]+)?)\s+(-?[0-9]+(?:\.[0-9]+)?)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(location: 0, length: (text as NSString).length)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges == 4 else { return nil }
        let ns = text as NSString
        return (ns.substring(with: match.range(at: 1)), ns.substring(with: match.range(at: 2)),
                ns.substring(with: match.range(at: 3)))
    }

    private static func integralPhrase(_ text: String) -> (body: String, lower: String, upper: String)? {
        let pattern = #"^(?:integral|integrate)\s+(.+?)\s+from\s+(.+?)\s+to\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(location: 0, length: (text as NSString).length)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges == 4 else { return nil }
        let ns = text as NSString
        return (ns.substring(with: match.range(at: 1)), ns.substring(with: match.range(at: 2)),
                ns.substring(with: match.range(at: 3)))
    }

    private static func inferredVariables(in expression: String, declared: [String]) -> [String] {
        var result = declared
        let pattern = #"(?<![A-Za-z0-9_])[a-z](?![A-Za-z0-9_])"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let text = expression as NSString
            for match in regex.matches(in: expression, range: NSRange(location: 0, length: text.length)) {
                let name = text.substring(with: match.range)
                if name != "e", !result.contains(name) { result.append(name) }
            }
        }
        return result
    }

    private static func string(_ values: [String: ToolValue], _ name: String) -> String? {
        guard case let .string(value)? = values[name] else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func integer(_ values: [String: ToolValue], _ name: String) -> Int? {
        guard case let .integer(value)? = values[name] else { return nil }
        return value
    }

    private static func throwIfFailed(_ result: MathWorkerResult) throws {
        switch result.status {
        case .timeout: throw MathError.timeout
        case .cancelled: throw MathError.cancelled
        case .error:
            switch result.errorCode {
            case "invalid-assumption": throw MathError.invalidAssumption(result.errorMessage ?? "")
            case "contradictory-assumption": throw MathError.contradictoryAssumption(result.errorMessage ?? "")
            case "singular-matrix": throw MathError.singularMatrix
            case "division-by-zero": throw MathError.divisionByZero
            case "output-too-large": throw MathError.outputTooLarge
            case "unavailable": throw MathError.unavailable
            case "worker-failed": throw MathError.workerFailed(result.errorMessage ?? "")
            case let code?: throw MathError.engineError(code)
            case nil: throw MathError.engineError(result.errorMessage ?? "worker error")
            }
        default:
            return
        }
    }

    private static func toolValue(_ result: MathWorkerResult) -> ToolValue {
        var fields: [String: ToolValue] = [
            "status": .string(result.status.rawValue),
            "operation": .string(result.operation?.rawValue ?? ""),
            "message": .string(message(result)),
            "markdown": .string(markdown(result)),
        ]
        func add(_ key: String, _ value: String?) {
            if let value { fields[key] = .string(value) }
        }
        add("normalized", result.normalized)
        add("exact", result.exact)
        add("approx", result.approx)
        add("latex", result.latex)
        add("family", result.family)
        add("errorCode", result.errorCode)
        add("errorMessage", result.errorMessage)
        if let engine = result.engine {
            fields["engine"] = .object(["name": .string(engine.name), "version": .string(engine.version)])
        }
        if let matrix = result.matrix {
            fields["matrix"] = .array(matrix.map { .array($0.map { .string($0) }) })
        }
        if let solutions = result.solutions {
            fields["solutions"] = .array(solutions.map { .object($0.mapValues { .string($0) }) })
        }
        if !result.conditions.isEmpty {
            fields["conditions"] = .array(result.conditions.map { .string($0) })
        }
        if !result.warnings.isEmpty {
            fields["warnings"] = .array(result.warnings.map { .string($0) })
        }
        return .object(fields)
    }

    private static func markdown(_ result: MathWorkerResult) -> String {
        var parts: [String] = []
        if let latex = result.latex, !latex.isEmpty {
            parts.append("$$\n\(latex)\n$$")
        }
        switch result.status {
        case .noSolution:
            parts.append("Решений нет в выбранной области.")
        case .infiniteFamily:
            parts.append("Бесконечное семейство решений: \(result.family ?? result.exact ?? "—").")
        case .unevaluated:
            parts.append("Вычисление не доведено до результата; это не решение.")
        default:
            if let exact = result.exact { parts.append("Точный результат: `\(exact)`") }
            if let approx = result.approx { parts.append("Приближённо: `\(approx)`") }
            if !result.conditions.isEmpty {
                parts.append("Условия: \(result.conditions.joined(separator: "; "))")
            }
        }
        if !result.warnings.isEmpty {
            parts.append(result.warnings.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }

    private static func message(_ result: MathWorkerResult) -> String {
        let exact = result.exact ?? "—"
        switch result.status {
        case .noSolution:
            return "Решений нет в выбранной области."
        case .infiniteFamily:
            return "Бесконечное семейство решений: \(result.family ?? exact)."
        case .unevaluated:
            return "Вычисление не доведено до результата; это не решение."
        case .conditions:
            return "Результат с условиями: \(exact)."
        default:
            var text = "Точный результат: \(exact)"
            if let approx = result.approx { text += "\nПриближённо: \(approx)" }
            if !result.conditions.isEmpty { text += "\nУсловия: \(result.conditions.joined(separator: "; "))" }
            return text
        }
    }
}

actor MathToolEngine {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Bool, Never>
    }

    static let shared = MathToolEngine()
    private let runtimeOverride: MathRuntime?
    private var worker: MathWorker?
    private var busy = false
    private var waiters: [Waiter] = []

    init(runtime: MathRuntime? = nil) {
        runtimeOverride = runtime
    }

    func compute(_ parsed: MathParsedRequest) async throws -> MathWorkerResult {
        // acquire returns false only when the waiter was cancelled without
        // taking the lock. In that case compute must not call release().
        guard await acquire() else { throw CancellationError() }
        defer { release() }
        try Task.checkCancellation()
        if worker == nil {
            guard let runtime = runtimeOverride ?? MathRuntime.discover() else {
                throw MathError.unavailable
            }
            worker = MathWorker(runtime: runtime)
        }
        guard let worker else { throw MathError.unavailable }
        // MathWorker starts a fresh process for every request. A math error does
        // not invalidate the shared actor, so keep it for the next queued call.
        return try await worker.compute(parsed)
    }

    private func acquire() async -> Bool {
        if !busy { busy = true; return true }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiters.append(Waiter(id: id, continuation: continuation))
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: false)
    }

    private func release() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().continuation.resume(returning: true)
        }
    }
}
