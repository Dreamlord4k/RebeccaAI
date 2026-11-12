// A1 Speech spike: file-based, on-device SFSpeechRecognizer measurement.
//
// This tool is not part of the app. It never opens the microphone. It reads
// synthetic WAV clips from the fixed A1 corpus and writes hypotheses for
// scripts/voice-score.py. It refuses to trigger an authorization prompt unless
// --request-permission is passed explicitly.
//
// Build: sh spikes/a1-speech/build.sh
// Check: .build/a1-speech --check
// Run:   .build/a1-speech --request-permission

import AVFoundation
import Darwin
import Foundation
import Speech

setvbuf(stdout, nil, _IONBF, 0)

struct Clip: Decodable {
    let id: String
    let tags: [String]
    let expected_normalized: String
    let wav: String
    let duration_seconds: Double
}

struct Lock: Decodable {
    let voice: String
    let clips: [Clip]
}

struct Partial: Codable {
    let text: String
    let elapsedSeconds: Double
}

struct Hypothesis: Codable {
    let id: String
    let requestID: String
    let final: String?
    let partials: [Partial]
    let firstPartialSeconds: Double?
    let finalSeconds: Double?
    let maxRSSBytes: Int64?
    let error: String?
}

enum Exit: Int32 {
    case ok = 0
    case usage = 2
    case permission = 3
    case unavailable = 4
    case failed = 5
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
var audioDir = root.appendingPathComponent(".build/voice-corpus")
var lockPath = root.appendingPathComponent("tests/fixtures/voice/manifest.lock.json")
var outputPath = root.appendingPathComponent(".build/voice-corpus/hypotheses.json")
var requestPermission = false
var checkOnly = false
var limit: Int?
var onlyClip: String?
var timeoutSeconds = 60.0

var args = Array(CommandLine.arguments.dropFirst())
var index = 0
func nextArg(_ name: String) -> String {
    index += 1
    guard index < args.count else {
        FileHandle.standardError.write("missing value for \(name)\n".data(using: .utf8)!)
        exit(Exit.usage.rawValue)
    }
    return args[index]
}
while index < args.count {
    let arg = args[index]
    switch arg {
    case "--audio-dir": audioDir = URL(fileURLWithPath: nextArg(arg))
    case "--lock": lockPath = URL(fileURLWithPath: nextArg(arg))
    case "--out": outputPath = URL(fileURLWithPath: nextArg(arg))
    case "--clip": onlyClip = nextArg(arg)
    case "--limit":
        guard let value = Int(nextArg(arg)), value > 0 else { exit(Exit.usage.rawValue) }
        limit = value
    case "--timeout":
        guard let value = Double(nextArg(arg)), value > 0 else { exit(Exit.usage.rawValue) }
        timeoutSeconds = value
    case "--request-permission": requestPermission = true
    case "--check": checkOnly = true
    case "--help", "-h":
        print("""
        usage: a1-speech [--audio-dir DIR] [--lock FILE] [--out FILE]
                         [--clip ID] [--limit N] [--timeout SEC]
                         [--check] [--request-permission]
        """)
        exit(Exit.ok.rawValue)
    default:
        FileHandle.standardError.write("unknown argument: \(arg)\n".data(using: .utf8)!)
        exit(Exit.usage.rawValue)
    }
    index += 1
}

guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU")) else {
    FileHandle.standardError.write("ru-RU recognizer is unavailable\n".data(using: .utf8)!)
    exit(Exit.unavailable.rawValue)
}

print("ru-RU available: \(recognizer.isAvailable)")
print("ru-RU on-device: \(recognizer.supportsOnDeviceRecognition)")
print("speech authorization: \(SFSpeechRecognizer.authorizationStatus().rawValue)")

if checkOnly {
    if !recognizer.supportsOnDeviceRecognition {
        FileHandle.standardError.write("on-device recognition is not supported\n".data(using: .utf8)!)
        exit(Exit.unavailable.rawValue)
    }
    print("check PASS (no permission requested, no audio read)")
    exit(Exit.ok.rawValue)
}

guard recognizer.supportsOnDeviceRecognition else {
    FileHandle.standardError.write("on-device recognition is not supported; refusing network fallback\n".data(using: .utf8)!)
    exit(Exit.unavailable.rawValue)
}

func waitForAuthorization() -> SFSpeechRecognizerAuthorizationStatus {
    var status = SFSpeechRecognizer.authorizationStatus()
    if status != .notDetermined { return status }
    guard requestPermission else {
        FileHandle.standardError.write("""
        speech authorization is notDetermined.
        Grant it in System Settings, then rerun with --request-permission (user action).
        """.data(using: .utf8)!)
        exit(Exit.permission.rawValue)
    }
    let semaphore = DispatchSemaphore(value: 0)
    SFSpeechRecognizer.requestAuthorization { newStatus in
        status = newStatus
        semaphore.signal()
    }
    _ = semaphore.wait(timeout: .now() + 120)
    return status
}

let authorization = waitForAuthorization()
guard authorization == .authorized else {
    FileHandle.standardError.write("speech authorization is \(authorization.rawValue), not authorized\n".data(using: .utf8)!)
    exit(Exit.permission.rawValue)
}

let decoder = JSONDecoder()
let lock: Lock
do {
    lock = try decoder.decode(Lock.self, from: Data(contentsOf: lockPath))
} catch {
    FileHandle.standardError.write("cannot read lock \(lockPath.path): \(error)\n".data(using: .utf8)!)
    exit(Exit.failed.rawValue)
}

var clips = lock.clips
if let onlyClip {
    clips = clips.filter { $0.id == onlyClip }
    if clips.isEmpty {
        FileHandle.standardError.write("clip not found: \(onlyClip)\n".data(using: .utf8)!)
        exit(Exit.usage.rawValue)
    }
}
if let limit { clips = Array(clips.prefix(limit)) }

func currentRSS() -> Int64? {
    var usage = rusage()
    guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
    return Int64(usage.ru_maxrss)
}

func transcribe(_ clip: Clip, url: URL) -> Hypothesis {
    let requestID = UUID().uuidString
    let started = CFAbsoluteTimeGetCurrent()
    let stateLock = NSLock()
    var partials: [Partial] = []
    var finalText: String?
    var firstPartial: Double?
    var finalSeconds: Double?
    var failure: String?
    var finished = false

    guard let audioFile = try? AVAudioFile(forReading: url) else {
        return Hypothesis(id: clip.id, requestID: requestID, final: nil, partials: [],
                          firstPartialSeconds: nil, finalSeconds: nil,
                          maxRSSBytes: currentRSS(), error: "cannot open \(url.lastPathComponent)")
    }
    let format = audioFile.processingFormat
    guard format.sampleRate > 0, format.channelCount > 0 else {
        return Hypothesis(id: clip.id, requestID: requestID, final: nil, partials: [],
                          firstPartialSeconds: nil, finalSeconds: nil,
                          maxRSSBytes: currentRSS(), error: "invalid audio format")
    }

    // The app will use the live buffer request; use the same path here so the
    // measured partial behavior is not a URL/file transcription shortcut.
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    request.taskHint = .dictation
    request.addsPunctuation = false

    func pump(_ seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(max(0.001, seconds))
        repeat {
            RunLoop.current.run(mode: .default,
                                before: min(deadline, Date().addingTimeInterval(0.02)))
        } while Date() < deadline
    }

    let task = recognizer.recognitionTask(with: request) { result, error in
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !finished else { return }
        let elapsed = CFAbsoluteTimeGetCurrent() - started
        if let result {
            let text = result.bestTranscription.formattedString
            if result.isFinal {
                finalText = text
                finalSeconds = elapsed
                finished = true
                return
            }
            if firstPartial == nil, !text.isEmpty {
                firstPartial = elapsed
            }
            if partials.last?.text != text {
                partials.append(Partial(text: text, elapsedSeconds: elapsed))
            }
        }
        if let error {
            failure = String(describing: error)
            finished = true
        }
    }

    let chunkFrames = AVAudioFrameCount(max(1, Int(format.sampleRate * 0.1)))
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else {
        task.cancel()
        return Hypothesis(id: clip.id, requestID: requestID, final: nil, partials: [],
                          firstPartialSeconds: nil, finalSeconds: nil,
                          maxRSSBytes: currentRSS(), error: "cannot allocate audio buffer")
    }

    let deadline = started + timeoutSeconds
    while CFAbsoluteTimeGetCurrent() < deadline {
        stateLock.lock()
        let done = finished
        stateLock.unlock()
        if done { break }
        do {
            try audioFile.read(into: buffer, frameCount: chunkFrames)
        } catch {
            let ns = error as NSError
            if ns.domain == NSOSStatusErrorDomain && ns.code == -39 {
                break // eofErr: AVAudioFile throws at end of file on this SDK
            }
            stateLock.lock()
            failure = "audio read: \(error)"
            finished = true
            stateLock.unlock()
            break
        }
        if buffer.frameLength == 0 { break }
        request.append(buffer)
        // Real-time pacing: partial latency is measured as a live session,
        // not by feeding the whole file instantly.
        pump(Double(buffer.frameLength) / format.sampleRate)
    }
    request.endAudio()

    while CFAbsoluteTimeGetCurrent() < deadline {
        stateLock.lock()
        let done = finished
        stateLock.unlock()
        if done { break }
        pump(0.02)
    }
    stateLock.lock()
    if !finished {
        failure = "timeout after \(timeoutSeconds)s"
        finished = true
    }
    let hypothesis = Hypothesis(
        id: clip.id,
        requestID: requestID,
        final: finalText,
        partials: partials,
        firstPartialSeconds: firstPartial,
        finalSeconds: finalSeconds,
        maxRSSBytes: currentRSS(),
        error: failure
    )
    stateLock.unlock()
    task.cancel()
    return hypothesis
}

var hypotheses: [Hypothesis] = []
for (position, clip) in clips.enumerated() {
    let url = audioDir.appendingPathComponent(clip.wav)
    guard FileManager.default.fileExists(atPath: url.path) else {
        FileHandle.standardError.write("missing clip: \(url.path)\n".data(using: .utf8)!)
        exit(Exit.failed.rawValue)
    }
    let hypothesis = transcribe(clip, url: url)
    hypotheses.append(hypothesis)
    let index = String(format: "%02d", position + 1)
    let result = hypothesis.final.map { "“\($0)”" } ?? "nil"
    let first = hypothesis.firstPartialSeconds.map { String(format: "%.2fs", $0) } ?? "—"
    let total = hypothesis.finalSeconds.map { String(format: "%.2fs", $0) } ?? "—"
    print("\(index) \(clip.id) first=\(first) final=\(total) \(result)")
    if let error = hypothesis.error { print("    error: \(error)") }

    // Checkpoint after every clip, so an interrupted run keeps prior answers.
    do {
        try FileManager.default.createDirectory(at: outputPath.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let data = try JSONEncoder.pretty.encode(hypotheses)
        try data.write(to: outputPath, options: .atomic)
    } catch {
        FileHandle.standardError.write("cannot write checkpoint \(outputPath.path): \(error)\n".data(using: .utf8)!)
        exit(Exit.failed.rawValue)
    }
}

print("hypotheses: \(outputPath.path)")
print("score: python3 scripts/voice-score.py --hypotheses \(outputPath.path) --lock \(lockPath.path) --gate")

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
