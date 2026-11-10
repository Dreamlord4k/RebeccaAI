import Foundation

public enum ContextBudgetError: Error, LocalizedError, Equatable, Sendable {
    case invalidContext(Int)
    case incompatibleReserve(contextTokens: Int, outputReserve: Int, safetyMargin: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidContext(let value):
            "Контекст модели должен быть положительным (сейчас \(value))."
        case .incompatibleReserve(let context, let output, let safety):
            "Резервы не помещаются в контекст \(context): ответ \(output) + запас \(safety). Уменьшите резерв ответа или увеличьте контекст."
        }
    }
}

/// One bounded budget for a model request. All arithmetic is integer and
/// deterministic; the numbers are estimates, not a tokenizer claim.
public struct ContextBudget: Equatable, Sendable {
    public static let safetyPercent = 10
    public static let summaryPerMille = 125
    public static let summaryTokenCap = 1024
    public static let compactionPercent = 80

    public let contextTokens: Int
    public let outputReserve: Int
    public let safetyMargin: Int
    /// Input budget for system + tools + current + summary + recent.
    public let availableInput: Int
    /// Maximum estimated tokens of a replacement summary.
    public let summaryCap: Int
    /// Prompt estimate that triggers compaction before a request.
    public let compactionTrigger: Int
    /// Minimum space kept for the newest complete turns while compacting.
    public let minimumRecentReserve: Int

    public init(contextTokens: Int, outputReserve: Int) throws {
        guard contextTokens > 0 else { throw ContextBudgetError.invalidContext(contextTokens) }
        let safety = (contextTokens * Self.safetyPercent + 99) / 100
        let available = contextTokens - outputReserve - safety
        guard available > 0 else {
            throw ContextBudgetError.incompatibleReserve(
                contextTokens: contextTokens, outputReserve: outputReserve,
                safetyMargin: safety
            )
        }
        self.contextTokens = contextTokens
        self.outputReserve = max(0, outputReserve)
        self.safetyMargin = safety
        self.availableInput = available
        self.summaryCap = min(Self.summaryTokenCap, contextTokens * Self.summaryPerMille / 1000)
        self.compactionTrigger = available * Self.compactionPercent / 100
        self.minimumRecentReserve = min(512, available / 4)
        guard summaryCap + minimumRecentReserve < available else {
            throw ContextBudgetError.incompatibleReserve(
                contextTokens: contextTokens, outputReserve: outputReserve,
                safetyMargin: safety
            )
        }
    }

    public func summaryFits(_ estimatedTokens: Int) -> Bool {
        estimatedTokens >= 0 && estimatedTokens <= summaryCap
    }

    public func needsCompaction(estimatedInputTokens: Int) -> Bool {
        estimatedInputTokens > compactionTrigger
    }
}
