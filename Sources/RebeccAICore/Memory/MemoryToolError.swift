import Foundation

public enum MemoryToolError: Error, LocalizedError {
    case unavailable, unauthorized
    public var errorDescription: String? {
        switch self {
        case .unavailable: "Память недоступна."
        case .unauthorized: "Для изменения памяти нужна прямая просьба пользователя."
        }
    }
}
