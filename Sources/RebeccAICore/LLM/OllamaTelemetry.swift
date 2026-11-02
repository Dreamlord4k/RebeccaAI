import Foundation

public struct OllamaTelemetry: Equatable, Sendable {
    public let promptTokens: Int?
    public let generatedTokens: Int?
    public let generationNanoseconds: Int64?

    public init(promptTokens: Int?, generatedTokens: Int?, generationNanoseconds: Int64?) {
        self.promptTokens = promptTokens.flatMap { $0 >= 0 ? $0 : nil }
        self.generatedTokens = generatedTokens.flatMap { $0 >= 0 ? $0 : nil }
        self.generationNanoseconds = generationNanoseconds.flatMap { $0 > 0 ? $0 : nil }
    }

    public var tokensPerSecond: Double? {
        guard let generatedTokens, let generationNanoseconds else { return nil }
        let value = Double(generatedTokens) * 1_000_000_000 / Double(generationNanoseconds)
        return value.isFinite ? value : nil
    }
}
