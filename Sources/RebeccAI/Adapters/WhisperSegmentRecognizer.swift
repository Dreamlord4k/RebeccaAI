import Foundation
import RebeccAICore

/// File/HTTP adapter for the selected whisper.cpp model. It keeps one local
/// whisper-server process loaded and sends a WAV segment per recognition call.
/// This is the OS/process boundary; Core never imports whisper or AVFoundation.
public actor WhisperServerSegmentRecognizer: SegmentRecognizer {
    private let serverURL: URL
    private let modelURL: URL
    private let port: Int
    private let tempRoot: URL
    private var process: Process?
    private var currentTask: Task<(Data, URLResponse), any Error>?
    private var currentDirectory: URL?

    public init(serverURL: URL, modelURL: URL, port: Int = 18090,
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
        let directory = tempRoot.appendingPathComponent(requestID.uuidString,
                                                        isDirectory: true)
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        currentDirectory = directory
        defer {
            try? FileManager.default.removeItem(at: directory)
            currentDirectory = nil
        }
        let file = directory.appendingPathComponent("\(segmentID.uuidString).wav")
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
        let task = Task { try await URLSession.shared.data(for: request) }
        currentTask = task
        let (data, response) = try await task.value
        currentTask = nil
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw NSError(domain: "RebeccAI.Whisper", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "whisper-server rejected the segment"])
        }
        let object = try JSONSerialization.jsonObject(with: data)
        let text = (object as? [String: Any])?["text"] as? String ?? ""
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func cancel() async {
        currentTask?.cancel()
        currentTask = nil
        if let currentDirectory {
            try? FileManager.default.removeItem(at: currentDirectory)
            self.currentDirectory = nil
        }
    }

    public func shutdown() async {
        await cancel()
        process?.terminate()
        process = nil
    }

    private func ensureServer() async throws {
        if let process, process.isRunning { return }
        guard FileManager.default.fileExists(atPath: serverURL.path),
              FileManager.default.fileExists(atPath: modelURL.path) else {
            throw NSError(domain: "RebeccAI.Whisper", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "whisper runtime is missing"])
        }
        let process = Process()
        process.executableURL = serverURL
        process.arguments = ["-m", modelURL.path, "-l", "ru", "-nt",
                             "--host", "127.0.0.1", "--port", "\(port)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        self.process = process
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if !process.isRunning {
                self.process = nil
                throw NSError(domain: "RebeccAI.Whisper", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "whisper-server exited"])
            }
            if await ready() { return }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        process.terminate()
        self.process = nil
        throw NSError(domain: "RebeccAI.Whisper", code: 4,
                      userInfo: [NSLocalizedDescriptionKey: "whisper-server did not start"])
    }

    private func ready() async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1
        do {
            _ = try await URLSession.shared.data(for: request)
            return true
        } catch {
            return false
        }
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

    func shutdown() async {
        await session.shutdown()
        await recognizer.shutdown()
        adapter.shutdown()
    }
}
