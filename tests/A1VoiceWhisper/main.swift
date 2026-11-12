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
