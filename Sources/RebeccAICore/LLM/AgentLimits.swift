import Foundation

public enum AgentLimits {
    public static let maxToolRounds = 8
    public static let maxToolCalls = 16
    public static let maxIdenticalCalls = 2
    public static let maxConsecutiveFailures = 2
    public static let maxToolOutputCharacters = 8_000
    public static let truncatedSuffix = "… [сокращено]"
    public static let maxOllamaResponseBytes = 2 * 1024 * 1024
    public static let defaultQueueLimit = 10
    public static let defaultTimeoutSeconds = 120
    public static let timeoutRange = 1...3600
    public static let defaultTimeoutNanoseconds = UInt64(defaultTimeoutSeconds) * 1_000_000_000

    public static func boundToolOutput(_ output: String) -> String {
        guard output.count > maxToolOutputCharacters else { return output }
        return String(output.prefix(maxToolOutputCharacters - truncatedSuffix.count)) + truncatedSuffix
    }
}
