import Foundation
import RebeccAICore

struct SpotlightAdapter: FileSearchPort {
    func findFiles(query: String, limit: Int) async throws -> FileSearchResult {
        let expression = try SpotlightQuery.expression(query)
        let collector = SpotlightCollector(expression: expression, query: query, limit: limit)
        return try await withTaskCancellationHandler {
            let result = try await Task.detached { try collector.run() }.value
            try Task.checkCancellation()
            return result
        } onCancel: { collector.cancel() }
    }
}

private final class SpotlightCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var child: Process?
    private var cancelled = false
    private let expression: String
    private let query: String
    private let limit: Int

    init(expression: String, query: String, limit: Int) {
        self.expression = expression; self.query = query; self.limit = limit
    }

    func cancel() {
        lock.lock()
        cancelled = true
        if child?.isRunning == true { child?.terminate() }
        lock.unlock()
    }

    func run() throws -> FileSearchResult {
        guard (1...100).contains(limit) else { throw FileSearchError.invalidQuery }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-0", expression]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        lock.lock()
        if cancelled { lock.unlock(); throw CancellationError() }
        child = process
        do { try process.run() } catch { child = nil; lock.unlock(); throw error }
        lock.unlock()
        var pending = Data()
        var total = 0
        var paths: [String] = []
        var truncated = false
        do {
            while let bytes = try pipe.fileHandleForReading.read(upToCount: 8192), !bytes.isEmpty {
                total += bytes.count
                guard total <= 1_048_576 else { throw SpotlightError.outputLimit }
                pending.append(bytes)
                while let end = pending.firstIndex(of: 0) {
                    let record = pending.prefix(upTo: end)
                    if let path = String(data: record, encoding: .utf8), SpotlightQuery.matches(path: path, query: query) {
                        if paths.count == limit { truncated = true; break }
                        paths.append(path)
                    }
                    pending.removeSubrange(...end)
                }
                if truncated { if process.isRunning { process.terminate() }; break }
            }
        } catch {
            cancel()
            process.waitUntilExit()
            lock.lock(); child = nil; lock.unlock()
            throw error
        }
        process.waitUntilExit()
        lock.lock()
        let wasCancelled = cancelled
        child = nil
        lock.unlock()
        if wasCancelled { throw CancellationError() }
        guard truncated || process.terminationStatus == 0 else { throw SpotlightError.failed }
        return FileSearchResult(paths: paths, truncated: truncated)
    }
}

private enum SpotlightError: Error, LocalizedError {
    case outputLimit, failed
    var errorDescription: String? {
        switch self {
        case .outputLimit: "Поиск вернул слишком много данных."
        case .failed: "Поиск файлов завершился ошибкой."
        }
    }
}
