import Foundation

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

@main
struct A1WhisperAdapterCheck {
    static func main() async {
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
}
