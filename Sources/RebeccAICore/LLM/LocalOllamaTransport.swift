import Foundation

public struct LocalOllamaTransport: OllamaStreamingTransport {
    private let protocolClasses: [AnyClass]?
    public init() { protocolClasses = nil }
    init(protocolClasses: [AnyClass]) { self.protocolClasses = protocolClasses }
    public func send(_ request: URLRequest) async throws -> OllamaHTTPResponse {
        guard let url = request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "http", components.host == "127.0.0.1", components.port == 11434,
              components.user == nil, components.password == nil else { throw OllamaError.invalidEndpoint }
        let configuration = URLSessionConfiguration.ephemeral
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        configuration.timeoutIntervalForResource = request.timeoutInterval
        configuration.connectionProxyDictionary = ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0]
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw OllamaError.invalidResponse }
        var data = Data()
        for try await byte in bytes {
            guard data.count < AgentLimits.maxOllamaResponseBytes else { throw OllamaError.responseTooLarge }
            data.append(byte)
        }
        return OllamaHTTPResponse(status: http.statusCode, data: data)
    }

    public func stream(_ request: URLRequest, onLine: @escaping @Sendable (Data) async throws -> Void) async throws -> Int {
        guard let url = request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "http", components.host == "127.0.0.1", components.port == 11434,
              components.user == nil, components.password == nil else { throw OllamaError.invalidEndpoint }
        let configuration = URLSessionConfiguration.ephemeral
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        configuration.timeoutIntervalForResource = request.timeoutInterval
        configuration.connectionProxyDictionary = ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0]
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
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
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
