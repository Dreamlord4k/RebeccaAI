import Foundation

public struct LocalOllamaTransport: OllamaStreamingTransport {
    private let session: URLSession

    public init() {
        session = Self.makeSession(protocolClasses: nil)
    }

    init(protocolClasses: [AnyClass]) {
        session = Self.makeSession(protocolClasses: protocolClasses)
    }

    private static func makeSession(protocolClasses: [AnyClass]?) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        configuration.timeoutIntervalForResource = 3600
        configuration.connectionProxyDictionary = ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0]
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> OllamaHTTPResponse {
        try validate(request)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OllamaError.invalidResponse }
        guard data.count <= AgentLimits.maxOllamaResponseBytes else { throw OllamaError.responseTooLarge }
        return OllamaHTTPResponse(status: http.statusCode, data: data)
    }

    public func stream(_ request: URLRequest, onLine: @escaping @Sendable (Data) async throws -> Void) async throws -> Int {
        try validate(request)
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw OllamaError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { return http.statusCode }
        var framer = NDJSONFramer(limit: AgentLimits.maxOllamaResponseBytes)
        for try await byte in bytes {
            try Task.checkCancellation()
            let line: Data?
            do { line = try framer.append(byte) } catch { throw OllamaError.responseTooLarge }
            if let line { try await onLine(line) }
        }
        if let line = framer.finish() { try await onLine(line) }
        return http.statusCode
    }

    private func validate(_ request: URLRequest) throws {
        guard let url = request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "http", components.host == "127.0.0.1", components.port == 11434,
              components.user == nil, components.password == nil else { throw OllamaError.invalidEndpoint }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
