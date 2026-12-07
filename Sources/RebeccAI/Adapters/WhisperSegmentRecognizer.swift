import Darwin
import Foundation
import RebeccAICore

/// File/HTTP adapter for the selected whisper.cpp model. It keeps one local
/// whisper-server process loaded and sends a WAV segment per recognition call.
/// This is the OS/process boundary; Core never imports whisper or AVFoundation.
public actor WhisperServerSegmentRecognizer: SegmentRecognizer {
    private static let startupTimeout: TimeInterval = 90
    private let serverURL: URL
    private let modelURL: URL
    nonisolated(unsafe) private var port: Int
    private let tempRoot: URL
    private struct InFlight {
        let token: UUID
        let task: Task<String, any Error>
    }

    nonisolated(unsafe) private var process: Process?
    private let processLock = NSLock()
    private var inFlight: InFlight?
    private var cancelGeneration: UInt64 = 0
    private var tempDirectories: Set<URL> = []
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(serverURL: URL, modelURL: URL, port: Int = 0,
                tempRoot: URL? = nil) {
        self.serverURL = serverURL
        self.modelURL = modelURL
        self.port = port
        self.tempRoot = tempRoot ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("RebeccAI-Dictation", isDirectory: true)
    }

    public func recognize(samples: [Int16], sampleRate: Int,
                          requestID: UUID, segmentID: UUID) async throws -> String {
        try await ensureServer()
        await acquire()
        defer { release() }
        let generation = cancelGeneration
        guard generation == cancelGeneration else { throw CancellationError() }
        let callID = UUID()
        let directory = tempRoot
            .appendingPathComponent(requestID.uuidString, isDirectory: true)
            .appendingPathComponent(callID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        tempDirectories.insert(directory)
        let file = directory.appendingPathComponent("segment.wav")
        try wavData(samples: samples, sampleRate: sampleRate).write(to: file,
                                                                   options: .atomic)
        let boundary = "----RebeccAI-\(UUID().uuidString)"
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"segment.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(try Data(contentsOf: file))
        body.append("\r\n".data(using: .utf8)!)
        for (name, value) in [("response_format", "json"), ("temperature", "0.0")] {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/inference")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("multipart/form-data; boundary=\(boundary)",
                         forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let task = Task<String, any Error> {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200 else {
                throw NSError(domain: "RebeccAI.Whisper", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "whisper-server rejected the segment"])
            }
            let object = try JSONSerialization.jsonObject(with: data)
            let text = (object as? [String: Any])?["text"] as? String ?? ""
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let token = UUID()
        inFlight = InFlight(token: token, task: task)
        defer {
            try? FileManager.default.removeItem(at: directory)
            tempDirectories.remove(directory)
            if inFlight?.token == token { inFlight = nil }
        }
        return try await task.value
    }

    public func prewarm() async {
        try? await ensureServer()
    }

    public func cancel() async {
        cancelGeneration &+= 1
        let active = inFlight
        inFlight = nil
        active?.task.cancel()
        if let active {
            _ = try? await active.task.value
        }
        for directory in tempDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        tempDirectories.removeAll()
    }

    private func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func release() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }

    public func shutdown() async {
        await cancel()
        terminateNow()
    }

    /// Synchronous safety net for application termination: stop the child
    /// process even if the async shutdown path cannot be awaited.
    nonisolated func terminateNow() {
        processLock.lock()
        let running = process
        process = nil
        processLock.unlock()
        running?.terminate()
        if port > 0 {
            let killer = Process()
            killer.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            killer.arguments = ["-f", "whisper-server.*--port \(port)"]
            killer.standardOutput = FileHandle.nullDevice
            killer.standardError = FileHandle.nullDevice
            try? killer.run()
            killer.waitUntilExit()
        }
        try? FileManager.default.removeItem(at: tempRoot)
    }

    deinit {
        terminateNow()
    }

    private func ensureServer() async throws {
        let existing = processLock.withLock { process }
        if existing == nil, port > 0, await ready() {
            throw NSError(domain: "RebeccAI.Whisper", code: 5,
                          userInfo: [NSLocalizedDescriptionKey: "whisper port is already in use"])
        }
        if let existing, existing.isRunning {
            if await waitUntilReady(existing) { return }
            existing.terminate()
            processLock.withLock {
                if self.process === existing { self.process = nil }
            }
        }
        if port > 0, await ready() {
            throw NSError(domain: "RebeccAI.Whisper", code: 5,
                          userInfo: [NSLocalizedDescriptionKey: "whisper port is already in use"])
        }
        guard FileManager.default.fileExists(atPath: serverURL.path),
              FileManager.default.fileExists(atPath: modelURL.path) else {
            throw NSError(domain: "RebeccAI.Whisper", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "whisper runtime is missing"])
        }
        if port == 0 { port = Self.freePort() }
        let process = Process()
        process.executableURL = serverURL
        process.arguments = ["-m", modelURL.path, "-l", "ru", "-nt",
                             "--host", "127.0.0.1", "--port", "\(port)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        processLock.withLock { self.process = process }
        if await waitUntilReady(process) { return }
        process.terminate()
        processLock.withLock {
            if self.process === process { self.process = nil }
        }
        throw NSError(domain: "RebeccAI.Whisper", code: 4,
                      userInfo: [NSLocalizedDescriptionKey: "whisper-server did not start"])
    }

    private func waitUntilReady(_ process: Process) async -> Bool {
        let deadline = Date().addingTimeInterval(Self.startupTimeout)
        while Date() < deadline {
            if !process.isRunning { return false }
            if await ready() { return true }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return false
    }

    private func ready() async -> Bool {
        guard port > 0,
              let url = URL(string: "http://127.0.0.1:\(port)/") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private static func freePort() -> Int {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return 0 }
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, size)
            }
        }
        guard bound == 0 else { return 0 }
        var result = sockaddr_in()
        var resultSize = size
        let named = withUnsafeMutablePointer(to: &result) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(descriptor, $0, &resultSize)
            }
        }
        guard named == 0 else { return 0 }
        return Int(UInt16(bigEndian: result.sin_port))
    }

    private func wavData(samples: [Int16], sampleRate: Int) -> Data {
        var data = Data()
        func little<T: FixedWidthInteger>(_ value: T) {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        let byteRate = sampleRate * 2
        let dataSize = samples.count * 2
        data.append("RIFF".data(using: .utf8)!)
        little(UInt32(36 + dataSize))
        data.append("WAVE".data(using: .utf8)!)
        data.append("fmt ".data(using: .utf8)!)
        little(UInt32(16))
        little(UInt16(1))
        little(UInt16(1))
        little(UInt32(sampleRate))
        little(UInt32(byteRate))
        little(UInt16(2))
        little(UInt16(16))
        data.append("data".data(using: .utf8)!)
        little(UInt32(dataSize))
        for sample in samples { little(sample) }
        return data
    }
}

/// App-side composition. Returns nil when the runtime/model is not bundled or
/// configured; the UI must show an unavailable state, not silently record.
@MainActor
final class VoiceRuntime {
    let adapter: AudioCaptureAdapter
    let recognizer: WhisperServerSegmentRecognizer
    let session: AudioCaptureSession

    init?(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let server = environment["REBECCAI_WHISPER_SERVER"].map(URL.init(fileURLWithPath:))
            ?? Bundle.main.resourceURL?.appendingPathComponent("whisper/whisper-server")
        let model = environment["REBECCAI_WHISPER_MODEL"].map(URL.init(fileURLWithPath:))
            ?? Bundle.main.resourceURL?.appendingPathComponent(
                "whisper/ggml-whisper-podlodka-turbo-q8_0.bin")
        guard let server, let model,
              FileManager.default.fileExists(atPath: server.path),
              FileManager.default.fileExists(atPath: model.path) else { return nil }
        let adapter = AudioCaptureAdapter()
        let recognizer = WhisperServerSegmentRecognizer(serverURL: server, modelURL: model)
        let recognition = RecognitionStream(recognizer: recognizer)
        self.adapter = adapter
        self.recognizer = recognizer
        self.session = AudioCaptureSession(port: adapter, recognition: recognition,
                                           finalizationTimeout: 30)
    }

    func prewarm() async {
        await recognizer.prewarm()
    }

    func shutdown() async {
        await session.shutdown()
        await recognizer.shutdown()
        adapter.shutdown()
    }

    nonisolated func terminateNow() {
        adapter.shutdown()
        recognizer.terminateNow()
    }
}
