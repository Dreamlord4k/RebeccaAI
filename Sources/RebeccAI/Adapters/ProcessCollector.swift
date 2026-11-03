import Foundation

final class ProcessCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    private let outputLimit = 1_048_576

    func cancel() {
        lock.lock()
        cancelled = true
        let running = process
        if running?.isRunning == true { running?.terminate() }
        lock.unlock()
    }

    func run() throws -> String {
        let child = Process()
        let pipe = Pipe()
        child.executableURL = URL(fileURLWithPath: "/bin/ps")
        child.arguments = ["-axo", "pid=,pcpu=,rss=,comm="]
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "C"
        child.environment = environment
        child.standardOutput = pipe
        child.standardError = FileHandle.nullDevice
        lock.lock()
        if cancelled { lock.unlock(); throw CancellationError() }
        process = child
        do { try child.run() } catch { process = nil; lock.unlock(); throw error }
        lock.unlock()
        var data = Data()
        do {
            while let chunk = try pipe.fileHandleForReading.read(upToCount: 65_536), !chunk.isEmpty {
                data.append(chunk)
                if data.count > outputLimit { throw ProcessCollectorError.outputLimit }
            }
        } catch {
            cancel()
            child.waitUntilExit()
            lock.lock(); process = nil; lock.unlock()
            throw error
        }
        child.waitUntilExit()
        lock.lock()
        let wasCancelled = cancelled
        process = nil
        lock.unlock()
        if wasCancelled { throw CancellationError() }
        guard child.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            throw ProcessCollectorError.failed
        }
        return text
    }
}

enum ProcessCollectorError: Error, LocalizedError {
    case outputLimit, failed
    var errorDescription: String? {
        switch self {
        case .outputLimit: "Список процессов превысил лимит."
        case .failed: "Не удалось получить список процессов."
        }
    }
}
