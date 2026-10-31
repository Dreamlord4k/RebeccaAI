import Foundation

public struct ShellResult: Sendable {
    public let stdout: String, stderr: String
    public let exitCode: Int
    public let truncated: Bool
    public init(stdout: String, stderr: String, exitCode: Int, truncated: Bool) {
        self.stdout = stdout; self.stderr = stderr; self.exitCode = exitCode; self.truncated = truncated
    }
}
public protocol ShellPort: Sendable {
    func run(command: String) async throws -> ShellResult
    func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult
}
public enum ShellError: Error, LocalizedError, Sendable {
    case invalidCommand, invalidTimeout, unavailable, spawn(Int32), timeout
    public var errorDescription: String? {
        switch self {
        case .invalidCommand: "Укажите непустые команду и объяснение."
        case .invalidTimeout: "Недопустимое время ожидания инструмента."
        case .unavailable: "Запуск команд недоступен."
        case .spawn(let code): "Не удалось запустить команду (код \(code))."
        case .timeout: "Превышено время выполнения команды."
        }
    }
}
