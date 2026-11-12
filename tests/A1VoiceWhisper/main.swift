import Foundation
import RebeccAICore

func readWAV(_ path: URL) throws -> ([Int16], Int) {
    let data = try Data(contentsOf: path)
    guard data.count > 44,
          String(data: data[0..<4], encoding: .ascii) == "RIFF",
          String(data: data[8..<12], encoding: .ascii) == "WAVE" else {
        throw NSError(domain: "A1", code: 1)
    }
    var offset = 12
    var sampleRate = 16_000
    while offset + 8 <= data.count {
        let name = String(data: data[offset..<(offset + 4)], encoding: .ascii) ?? ""
        let size = Int(data[offset + 4]) | Int(data[offset + 5]) << 8
            | Int(data[offset + 6]) << 16 | Int(data[offset + 7]) << 24
        if name == "fmt " {
            sampleRate = Int(data[offset + 12]) | Int(data[offset + 13]) << 8
                | Int(data[offset + 14]) << 16 | Int(data[offset + 15]) << 24
        }
        if name == "data" {
            let start = offset + 8
            let end = min(data.count, start + size)
            var samples: [Int16] = []
            samples.reserveCapacity((end - start) / 2)
            var index = start
            while index + 1 < end {
                let value = UInt16(data[index]) | UInt16(data[index + 1]) << 8
                samples.append(Int16(bitPattern: value))
                index += 2
            }
            return (samples, sampleRate)
        }
        offset += 8 + size + (size % 2)
    }
    throw NSError(domain: "A1", code: 2)
}

func hasAudioFiles(_ root: URL) -> Bool {
    guard let enumerator = FileManager.default.enumerator(at: root,
                                                          includingPropertiesForKeys: nil) else {
        return false
    }
    for case let url as URL in enumerator where url.pathExtension == "wav" {
        return true
    }
    return false
}

final class PartialLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [(UUID, Double, String)] = []
    func add(requestID: UUID, elapsed: Double, text: String) {
        lock.lock(); defer { lock.unlock() }
        values.append((requestID, elapsed, text))
    }
    func snapshot() -> [(Double, String)] {
        lock.lock(); defer { lock.unlock() }
        return values.map { ($0.1, $0.2) }
    }
    func first(requestID: UUID) -> Double? {
        lock.lock(); defer { lock.unlock() }
        return values.first { $0.0 == requestID }?.1
    }
}

struct PipelineClip: Decodable {
    let id: String
    let wav: String
    let text: String
}

struct PipelineLock: Decodable {
    let clips: [PipelineClip]
}

struct PipelineRow: Codable {
    let id: String
    let final: String?
    let error: String?
}

@main
struct A1WhisperAdapterCheck {
    static func main() async {
        if CommandLine.arguments.contains("--pipeline") {
            await runPipeline()
            return
        }
        if CommandLine.arguments.contains("--concurrency") {
            await runConcurrent()
            return
        }
        if CommandLine.arguments.contains("--lifecycle") {
            await runLifecycle()
            return
        }
        if CommandLine.arguments.contains("--latency") {
            await runLatency()
            return
        }
        if CommandLine.arguments.contains("--latency20") {
            await runLatency20()
            return
        }
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let server = URL(fileURLWithPath: "/opt/homebrew/bin/whisper-server")
        let model = root.appendingPathComponent(".build/whisper-models/bond005-q8_0.bin")
        let temp = root.appendingPathComponent(".build/a1-whisper/adapter-temp")
        try? FileManager.default.removeItem(at: temp)
        guard FileManager.default.fileExists(atPath: model.path) else {
            print("SKIP: model missing")
            exit(0)
        }
        do {
            let (samples, rate) = try readWAV(root.appendingPathComponent(".build/voice-corpus/a1-04.wav"))
            let recognizer = WhisperServerSegmentRecognizer(
                serverURL: server, modelURL: model, port: 18090, tempRoot: temp)
            let text = try await recognizer.recognize(
                samples: samples, sampleRate: rate,
                requestID: UUID(), segmentID: UUID())
            let lowered = text.lowercased()
            let ok = !text.isEmpty && (lowered.contains("эндпоинт") || lowered.contains("json"))
            print("adapter text: \(text)")
            print("audio temp files after recognize:", hasAudioFiles(temp))
            await recognizer.shutdown()
            if ok && !hasAudioFiles(temp) {
                print("PASS whisper adapter")
                exit(0)
            }
            print("FAIL whisper adapter")
            exit(1)
        } catch {
            print("FAIL whisper adapter: \(error)")
            exit(1)
        }
    }

    static func serverRunning(port: Int) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-f", "whisper-server.*--port \(port)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    static func runConcurrent() async {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let model = root.appendingPathComponent(".build/whisper-models/bond005-q8_0.bin")
        let temp = root.appendingPathComponent(".build/a1-whisper/concurrent-temp")
        let server = URL(fileURLWithPath: "/opt/homebrew/bin/whisper-server")
        guard FileManager.default.fileExists(atPath: model.path) else {
            print("SKIP concurrency: model missing"); exit(0)
        }
        try? FileManager.default.removeItem(at: temp)
        do {
            let (first, rateA) = try readWAV(root.appendingPathComponent(".build/voice-corpus/a1-01.wav"))
            let (second, rateB) = try readWAV(root.appendingPathComponent(".build/voice-corpus/a1-04.wav"))
            let recognizer = WhisperServerSegmentRecognizer(
                serverURL: server, modelURL: model, port: 18092, tempRoot: temp)
            async let a = recognizer.recognize(samples: first, sampleRate: rateA,
                                               requestID: UUID(), segmentID: UUID())
            async let b = recognizer.recognize(samples: second, sampleRate: rateB,
                                               requestID: UUID(), segmentID: UUID())
            let (textA, textB) = try await (a, b)
            let ok = !textA.isEmpty && !textB.isEmpty && textA != textB &&
                !hasAudioFiles(temp)
            await recognizer.shutdown()
            print("concurrent A:", textA)
            print("concurrent B:", textB)
            print(ok ? "PASS whisper concurrency" : "FAIL whisper concurrency")
            exit(ok ? 0 : 1)
        } catch {
            print("FAIL whisper concurrency: \(error)")
            exit(1)
        }
    }

    static func runLifecycle() async {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let model = root.appendingPathComponent(".build/whisper-models/bond005-q8_0.bin")
        let temp = root.appendingPathComponent(".build/a1-whisper/lifecycle-temp")
        let server = URL(fileURLWithPath: "/opt/homebrew/bin/whisper-server")
        guard FileManager.default.fileExists(atPath: model.path) else {
            print("SKIP lifecycle: model missing"); exit(0)
        }
        try? FileManager.default.removeItem(at: temp)
        do {
            let (samples, rate) = try readWAV(root.appendingPathComponent(".build/voice-corpus/a1-01.wav"))
            let recognizer = WhisperServerSegmentRecognizer(
                serverURL: server, modelURL: model, port: 18093, tempRoot: temp)
            _ = try await recognizer.recognize(samples: samples, sampleRate: rate,
                                               requestID: UUID(), segmentID: UUID())
            let before = serverRunning(port: 18093)
            recognizer.terminateNow()
            try? await Task.sleep(nanoseconds: 800_000_000)
            let after = serverRunning(port: 18093)
            let ok = before && !after && !hasAudioFiles(temp)
            print("server before:", before, "after:", after, "temp files:", hasAudioFiles(temp))
            print(ok ? "PASS whisper lifecycle" : "FAIL whisper lifecycle")
            exit(ok ? 0 : 1)
        } catch {
            print("FAIL whisper lifecycle: \(error)")
            exit(1)
        }
    }

    static func runLatency() async {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let model = root.appendingPathComponent(".build/whisper-models/bond005-q8_0.bin")
        let temp = root.appendingPathComponent(".build/a1-whisper/latency-temp")
        let server = URL(fileURLWithPath: "/opt/homebrew/bin/whisper-server")
        guard FileManager.default.fileExists(atPath: model.path) else {
            print("SKIP latency: model missing"); exit(0)
        }
        try? FileManager.default.removeItem(at: temp)
        do {
            let (one, rate) = try readWAV(root.appendingPathComponent(".build/voice-corpus/a1-01.wav"))
            let long = Array(repeating: one, count: 5).flatMap { $0 }
            let recognizer = WhisperServerSegmentRecognizer(
                serverURL: server, modelURL: model, port: 18094, tempRoot: temp)
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 1.0,
                                           silenceEnd: 0.6,
                                           minSpeech: 0.15)
            let started = Date()
            let requestID = UUID()
            await stream.begin(requestID: requestID)
            let partialLog = PartialLog()
            let collector = Task {
                for await event in stream.events {
                    if case .partial(let transcript) = event {
                        partialLog.add(requestID: transcript.requestID,
                                       elapsed: Date().timeIntervalSince(started),
                                       text: transcript.text)
                    }
                }
            }
            var offset = 0
            while offset < long.count {
                let end = min(offset + 1600, long.count)
                let frame = AudioFrame(samples: Array(long[offset..<end]),
                                       sampleRate: rate, timestamp: 0)
                await stream.accept(frame, requestID: requestID)
                offset = end
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            let text = await stream.finish(requestID: requestID)
            collector.cancel()
            let partials = partialLog.snapshot()
            let first = partials.first?.0
            let last = partials.last?.0
            let ok = first != nil && last != nil && !(text ?? "").isEmpty && !hasAudioFiles(temp)
            await recognizer.shutdown()
            print(String(format: "first partial %.3fs; last partial %.3fs; "
                         + "partials %d; text chars %d", first ?? -1,
                         last ?? -1, partials.count, text?.count ?? 0))
            print(ok ? "PASS whisper real latency" : "FAIL whisper real latency")
            exit(ok ? 0 : 1)
        } catch {
            print("FAIL whisper real latency: \(error)")
            exit(1)
        }
    }

    static func runLatency20() async {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let model = root.appendingPathComponent(".build/whisper-models/bond005-q8_0.bin")
        let temp = root.appendingPathComponent(".build/a1-whisper/latency20-temp")
        let server = URL(fileURLWithPath: "/opt/homebrew/bin/whisper-server")
        let lockURL = root.appendingPathComponent("tests/fixtures/voice/manifest.lock.json")
        guard FileManager.default.fileExists(atPath: model.path),
              let lockData = try? Data(contentsOf: lockURL),
              let lock = try? JSONDecoder().decode(PipelineLock.self, from: lockData) else {
            print("SKIP latency20: model/lock missing"); exit(0)
        }
        try? FileManager.default.removeItem(at: temp)
        do {
            let recognizer = WhisperServerSegmentRecognizer(
                serverURL: server, modelURL: model, port: 18095, tempRoot: temp)
            await recognizer.prewarm()
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 1.0,
                                           silenceEnd: 0.6,
                                           minSpeech: 0.15)
            let log = PartialLog()
            let collector = Task {
                for await event in stream.events {
                    if case .partial(let transcript) = event {
                        log.add(requestID: transcript.requestID,
                                elapsed: Date().timeIntervalSince1970,
                                text: transcript.text)
                    }
                }
            }
            var rows: [[String: Any]] = []
            for clip in lock.clips where !clip.text.trimmingCharacters(in: .whitespaces).isEmpty {
                let (samples, rate) = try readWAV(root.appendingPathComponent(".build/voice-corpus/\(clip.wav)"))
                let requestID = UUID()
                let started = Date().timeIntervalSince1970
                await stream.begin(requestID: requestID)
                var offset = 0
                while offset < samples.count {
                    let end = min(offset + 1600, samples.count)
                    let frame = AudioFrame(samples: Array(samples[offset..<end]),
                                           sampleRate: rate, timestamp: 0)
                    await stream.accept(frame, requestID: requestID)
                    offset = end
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                _ = await stream.finish(requestID: requestID)
                let first = log.first(requestID: requestID).map { $0 - started }
                rows.append(["id": clip.id, "firstPartialSeconds": first as Any])
                print(clip.id, first.map { String(format: "%.3f", $0) } ?? "—")
            }
            collector.cancel()
            let out = root.appendingPathComponent(".build/a1-whisper/latency20.json")
            let data = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: out)
            await recognizer.shutdown()
            try? await Task.sleep(nanoseconds: 500_000_000)
            let tempOK = !hasAudioFiles(temp)
            print("temp files:", tempOK)
            print("latency20:", out.path)
            exit(tempOK ? 0 : 1)
        } catch {
            print("FAIL latency20: \(error)")
            exit(1)
        }
    }

    static func runPipeline() async {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let lockURL = root.appendingPathComponent("tests/fixtures/voice/manifest.lock.json")
        let audioDir = root.appendingPathComponent(".build/voice-corpus")
        let outDir = root.appendingPathComponent(".build/a1-whisper/pipeline")
        let temp = root.appendingPathComponent(".build/a1-whisper/pipeline-temp")
        let model = root.appendingPathComponent(".build/whisper-models/bond005-q8_0.bin")
        let server = URL(fileURLWithPath: "/opt/homebrew/bin/whisper-server")
        guard FileManager.default.fileExists(atPath: model.path),
              let lockData = try? Data(contentsOf: lockURL),
              let lock = try? JSONDecoder().decode(PipelineLock.self, from: lockData) else {
            print("SKIP pipeline: model/lock missing")
            exit(0)
        }
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let recognizer = WhisperServerSegmentRecognizer(
            serverURL: server, modelURL: model, port: 18091, tempRoot: temp)
        let stream = RecognitionStream(recognizer: recognizer,
                                       partialInterval: 1.0,
                                       silenceEnd: 0.6,
                                       minSpeech: 0.15)
        var rows: [PipelineRow] = []
        do {
            for clip in lock.clips {
                let (samples, rate) = try readWAV(audioDir.appendingPathComponent(clip.wav))
                let requestID = UUID()
                let started = Date().timeIntervalSince1970
                await stream.begin(requestID: requestID)
                var offset = 0
                while offset < samples.count {
                    let end = min(offset + 1600, samples.count)
                    let frame = AudioFrame(samples: Array(samples[offset..<end]),
                                           sampleRate: rate, timestamp: 0)
                    await stream.accept(frame, requestID: requestID)
                    offset = end
                }
                let text = await stream.finish(requestID: requestID)
                rows.append(PipelineRow(id: clip.id, final: text, error: nil))
                print(clip.id, text ?? "<empty>")
            }
        } catch {
            print("FAIL pipeline: \(error)")
            await recognizer.shutdown()
            exit(1)
        }
        let data = try? JSONEncoder().encode(rows)
        try? data?.write(to: outDir.appendingPathComponent("hypotheses.json"))
        let tempFiles = hasAudioFiles(temp)
        await recognizer.shutdown()
        print("pipeline temp files after run:", tempFiles)
        print("pipeline hypotheses:", outDir.appendingPathComponent("hypotheses.json").path)
        exit(tempFiles ? 1 : 0)
    }
}
