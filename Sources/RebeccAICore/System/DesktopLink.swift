import Foundation

public enum DesktopLinkError: Error, LocalizedError, Sendable {
    case invalidURL, invalidBundleID, invalidQuery, unavailable, applicationNotFound
    public var errorDescription: String? {
        switch self {
        case .invalidURL: "Разрешены только корректные адреса http и https без имени пользователя и пароля."
        case .invalidBundleID: "Некорректный идентификатор приложения."
        case .invalidQuery: "Введите непустой поисковый запрос."
        case .unavailable: "Открытие приложений и ссылок недоступно."
        case .applicationNotFound: "Приложение с таким идентификатором не найдено."
        }
    }
}

public protocol DesktopLinkPort: Sendable {
    func openApplication(bundleID: String) async throws
    func openURL(_ url: URL) async throws
}

public enum DesktopLinkAction {
    public static func validatedURL(_ value: String) throws -> URL {
        guard value.utf8.count <= 2048, !value.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains($0) }),
              let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty, components.user == nil, components.password == nil,
              let url = components.url else { throw DesktopLinkError.invalidURL }
        return url
    }
    public static func youtubeURL(_ query: String) throws -> URL {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              query.count <= 200, !query.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw DesktopLinkError.invalidQuery
        }
        var components = URLComponents(string: "https://www.youtube.com/results")!
        components.percentEncodedQuery = "search_query=" + query.addingPercentEncoding(withAllowedCharacters:
            CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"))!
        return components.url!
    }
    public static func prepareURL(_ url: URL, context: ToolContext) throws -> PreparedToolAction {
        guard let desktop = context.desktopLinks else { throw DesktopLinkError.unavailable }
        return PreparedToolAction(preview: "Открыть адрес:\n\(url.absoluteString)") {
            try Task.checkCancellation()
            try await desktop.openURL(url)
            return .object(["status": .string("dispatched")])
        }
    }
    public static func prepareApp(_ bundleID: String, context: ToolContext) throws -> PreparedToolAction {
        let valid = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-")
        guard !bundleID.isEmpty, bundleID.count <= 200, bundleID.unicodeScalars.allSatisfy({ valid.contains($0) }) else {
            throw DesktopLinkError.invalidBundleID
        }
        guard let desktop = context.desktopLinks else { throw DesktopLinkError.unavailable }
        return PreparedToolAction(preview: "Открыть приложение с идентификатором:\n\(bundleID)") {
            try Task.checkCancellation()
            try await desktop.openApplication(bundleID: bundleID)
            return .object(["status": .string("launch_requested")])
        }
    }
}
