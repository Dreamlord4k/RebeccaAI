import Foundation

final class FakeSegmentRecognizer: SegmentRecognizer, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [Int] = []
    private var cancelled = 0
    private var failNext = false
    private var fixedText: String?
    private var delayNanos: UInt64 = 0

    init(fixedText: String? = nil) { self.fixedText = fixedText }

    func setDelay(_ nanos: UInt64) {
        lock.lock(); defer { lock.unlock() }
        delayNanos = nanos
    }

    func setFixedText(_ text: String?) {
        lock.lock(); defer { lock.unlock() }
        fixedText = text
    }

    func failOnce() {
        lock.lock(); defer { lock.unlock() }
        failNext = true
    }

    func recognize(samples: [Int16], sampleRate: Int,
                   requestID: UUID, segmentID: UUID) async throws -> String {
        lock.lock()
        calls.append(samples.count)
        let shouldFail = failNext
        failNext = false
        let delay = delayNanos
        let text = fixedText ?? "сегмент-\(calls.count)"
        lock.unlock()
        if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
        if shouldFail { throw NSError(domain: "fake", code: 1) }
        return text
    }

    func cancel() async {
        lock.lock(); defer { lock.unlock() }
        cancelled += 1
    }

    func snapshot() -> (calls: [Int], cancelled: Int) {
        lock.lock(); defer { lock.unlock() }
        return (calls, cancelled)
    }
}

actor EventCollector {
    private var values: [RecognitionEvent] = []
    func run(_ stream: AsyncStream<RecognitionEvent>) async {
        for await event in stream { values.append(event) }
    }
    func snapshot() -> [RecognitionEvent] { values }
}

var failures = 0
var passes = 0

func check(_ name: String, _ condition: Bool) {
    if condition { passes += 1; print("PASS \(name)") }
    else { failures += 1; print("FAIL \(name)") }
}

func tone(seconds: Double, rate: Int = 16_000) -> [Int16] {
    let count = Int(seconds * Double(rate))
    return (0..<count).map { index in
        Int16(3000 * sin(2 * Double.pi * 220 * Double(index) / Double(rate)))
    }
}

func silence(seconds: Double, rate: Int = 16_000) -> [Int16] {
    Array(repeating: 0, count: Int(seconds * Double(rate)))
}

func feed(_ stream: RecognitionStream, _ samples: [Int16], rate: Int = 16_000,
          requestID: UUID, chunk: Int = 1600) async {
    var offset = 0
    while offset < samples.count {
        let end = min(offset + chunk, samples.count)
        let frame = AudioFrame(samples: Array(samples[offset..<end]),
                               sampleRate: rate, timestamp: 0)
        await stream.accept(frame, requestID: requestID)
        offset = end
    }
}

@main
struct A1VoiceRecognitionChecks {
    static func main() async {
        // Silence produces no recognizer call and no final text.
        do {
            let recognizer = FakeSegmentRecognizer()
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 0.2,
                                           silenceEnd: 0.2,
                                           minSpeech: 0.05)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, silence(seconds: 0.6), requestID: id)
            let text = await stream.finish(requestID: id)
            check("silence does not call recognizer", recognizer.snapshot().calls.isEmpty)
            check("silence finishes without text", text == nil)
        }

        // Growing speech segment produces a final text and revisions.
        do {
            let recognizer = FakeSegmentRecognizer(fixedText: "привет мир")
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 0.2,
                                           silenceEnd: 0.2,
                                           minSpeech: 0.05)
            let collector = EventCollector()
            Task { await collector.run(stream.events) }
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 0.4), requestID: id)
            try? await Task.sleep(nanoseconds: 50_000_000)
            let text = await stream.finish(requestID: id)
            check("speech finish returns full text", text == "привет мир")
            let events = await collector.snapshot()
            let partials = events.compactMap { event -> TranscriptEvent? in
                if case .partial(let value) = event { return value }
                return nil
            }
            check("partials use one requestID", partials.allSatisfy { $0.requestID == id })
            check("revision increases", zip(partials, partials.dropFirst()).allSatisfy {
                $0.revision < $1.revision
            })
        }

        // VAD silence splits segments; final concatenates without duplication.
        do {
            let recognizer = FakeSegmentRecognizer(fixedText: "слово")
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 0.2,
                                           silenceEnd: 0.2,
                                           minSpeech: 0.05)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 0.3), requestID: id)
            await feed(stream, silence(seconds: 0.3), requestID: id)
            await feed(stream, tone(seconds: 0.3), requestID: id)
            let text = await stream.finish(requestID: id)
            check("two VAD segments recognized", recognizer.snapshot().calls.count >= 2)
            check("VAD final joins segments once", text == "слово слово")
        }

        // Cancel clears the buffer and cancels the recognizer.
        do {
            let recognizer = FakeSegmentRecognizer()
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 0.2,
                                           silenceEnd: 0.2,
                                           minSpeech: 0.05)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 0.3), requestID: id)
            await stream.cancel(requestID: id)
            let text = await stream.finish(requestID: id)
            check("cancel clears text", text == nil)
            check("cancel calls recognizer", recognizer.snapshot().cancelled == 1)
        }

        // 48 kHz frames are resampled to 16 kHz before recognition.
        do {
            let recognizer = FakeSegmentRecognizer(fixedText: "ресемпл")
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 1.0,
                                           silenceEnd: 0.5,
                                           minSpeech: 0.05)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 0.5, rate: 48_000), rate: 48_000,
                       requestID: id, chunk: 4096)
            _ = await stream.finish(requestID: id)
            let calls = recognizer.snapshot().calls
            check("resampled call exists", !calls.isEmpty)
            if let samples = calls.first {
                check("resampled length is near 16 kHz", abs(samples - 8_000) < 500)
            }
        }

        // Segment cap keeps the buffer bounded and starts another segment.
        do {
            let recognizer = FakeSegmentRecognizer(fixedText: "кусок")
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 1.0,
                                           silenceEnd: 1.0,
                                           minSpeech: 0.05,
                                           maxSegment: 0.5)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 1.2), requestID: id)
            _ = await stream.finish(requestID: id)
            let calls = recognizer.snapshot().calls
            check("max segment creates multiple calls", calls.count >= 2)
            check("max segment samples bounded", calls.allSatisfy { $0 <= 12_000 })
        }

        // Stale requestID is ignored.
        do {
            let recognizer = FakeSegmentRecognizer()
            let stream = RecognitionStream(recognizer: recognizer)
            let id = UUID()
            await stream.begin(requestID: id)
            await stream.accept(AudioFrame(samples: tone(seconds: 0.2),
                                           sampleRate: 16_000, timestamp: 0),
                                requestID: UUID())
            _ = await stream.finish(requestID: id)
            check("stale frame ignored", recognizer.snapshot().calls.isEmpty)
        }

        // Finish is idempotent: a second finish returns nil, not duplicated text.
        do {
            let recognizer = FakeSegmentRecognizer(fixedText: "один")
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 0.2,
                                           silenceEnd: 0.5,
                                           minSpeech: 0.05)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 0.3), requestID: id)
            let first = await stream.finish(requestID: id)
            let second = await stream.finish(requestID: id)
            check("first finish returns text", first == "один")
            check("second finish is empty", second == nil)
        }

        // Long text is returned intact; no hidden truncation in Core.
        do {
            let long = String(repeating: "а", count: 20_000)
            let recognizer = FakeSegmentRecognizer(fixedText: long)
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 1.0,
                                           silenceEnd: 0.5,
                                           minSpeech: 0.05)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 0.3), requestID: id)
            let text = await stream.finish(requestID: id)
            check("long transcript is not silently truncated", text?.count == 20_000)
        }

        // A partial in flight when a segment ends must not duplicate text.
        do {
            let recognizer = FakeSegmentRecognizer(fixedText: "текст")
            recognizer.setDelay(120_000_000)
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 0.1,
                                           silenceEnd: 0.2,
                                           minSpeech: 0.05)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 0.4), requestID: id)
            try? await Task.sleep(nanoseconds: 50_000_000)
            await feed(stream, silence(seconds: 0.3), requestID: id)
            let text = await stream.finish(requestID: id)
            check("slow partial does not duplicate final", text == "текст")
        }

        // A slow recognizer does not create an unbounded number of calls.
        do {
            let recognizer = FakeSegmentRecognizer(fixedText: "медленно")
            recognizer.setDelay(80_000_000)
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 0.1,
                                           silenceEnd: 0.5,
                                           minSpeech: 0.05)
            let id = UUID()
            await stream.begin(requestID: id)
            await feed(stream, tone(seconds: 1.5), requestID: id)
            _ = await stream.finish(requestID: id)
            let calls = recognizer.snapshot().calls
            check("slow recognizer calls bounded", calls.count < 20)
            check("slow recognizer samples bounded", calls.allSatisfy { $0 <= 24_000 })
        }

        // Recognition failure is reported, not hidden.
        do {
            let recognizer = FakeSegmentRecognizer()
            recognizer.failOnce()
            let stream = RecognitionStream(recognizer: recognizer,
                                           partialInterval: 10.0,
                                           silenceEnd: 0.5,
                                           minSpeech: 0.05)
            let collector = EventCollector()
            Task { await collector.run(stream.events) }
            let id = UUID()
            await stream.begin(requestID: id)
            await mediaFeedFailure(stream, id: id)
            try? await Task.sleep(nanoseconds: 50_000_000)
            let events = await collector.snapshot()
            check("recognizer failure emitted", events.contains {
                if case .failure(.engineUnavailable) = $0 { return true }; return false
            })
        }

        print("A1 recognition checks: \(passes) PASS, \(failures) FAIL")
        if failures > 0 { exit(1) }
    }

    static func mediaFeedFailure(_ stream: RecognitionStream, id: UUID) async {
        await feed(stream, tone(seconds: 0.3), requestID: id)
        _ = await stream.finish(requestID: id)
    }
}
