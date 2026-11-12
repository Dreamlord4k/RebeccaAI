import Foundation

final class FakePort: AudioCapturePort, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var authorizationValue: MicrophoneAuthorization = .authorized
    private(set) var requestAuthorizationValue: MicrophoneAuthorization = .authorized
    private var starts = 0
    private var stops = 0
    private var cancels = 0
    private var authorizationCalls = 0
    private var permissionRequests = 0
    private var lastStartID: UUID?
    private var lastStartOwner: CaptureOwner?
    private let stream: AsyncStream<AudioInputEvent>
    private let continuation: AsyncStream<AudioInputEvent>.Continuation

    init() {
        let pair = AsyncStream.makeStream(of: AudioInputEvent.self,
                                          bufferingPolicy: .bufferingNewest(256))
        stream = pair.stream
        continuation = pair.continuation
    }

    func setAuthorization(_ value: MicrophoneAuthorization,
                          requestResult: MicrophoneAuthorization? = nil) {
        lock.lock(); defer { lock.unlock() }
        authorizationValue = value
        requestAuthorizationValue = requestResult ?? value
    }

    func authorization() async -> MicrophoneAuthorization {
        lock.lock(); defer { lock.unlock() }
        authorizationCalls += 1
        return authorizationValue
    }

    func requestAuthorization() async -> MicrophoneAuthorization {
        lock.lock(); defer { lock.unlock() }
        permissionRequests += 1
        return requestAuthorizationValue
    }

    func start(requestID: UUID, owner: CaptureOwner) async throws {
        lock.lock(); defer { lock.unlock() }
        starts += 1
        lastStartID = requestID
        lastStartOwner = owner
    }

    func stop(requestID: UUID) async {
        lock.lock(); defer { lock.unlock() }
        stops += 1
    }

    func cancel(requestID: UUID) async {
        lock.lock(); defer { lock.unlock() }
        cancels += 1
    }

    func events() -> AsyncStream<AudioInputEvent> { stream }
    func emit(_ event: AudioInputEvent) { continuation.yield(event) }

    func snapshot() -> (starts: Int, stops: Int, cancels: Int,
                        authorizationCalls: Int, permissionRequests: Int,
                        lastStartID: UUID?, lastStartOwner: CaptureOwner?) {
        lock.lock(); defer { lock.unlock() }
        return (starts, stops, cancels, authorizationCalls, permissionRequests,
                lastStartID, lastStartOwner)
    }
}

final class FakeClock: CaptureClock, @unchecked Sendable {
    private struct Sleeper {
        let deadline: TimeInterval
        let continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var now: TimeInterval = 0
    private var sleepers: [Sleeper] = []

    func sleep(seconds: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            let deadline = now + seconds
            sleepers.append(Sleeper(deadline: deadline, continuation: continuation))
            lock.unlock()
        }
    }

    func advance(seconds: TimeInterval) {
        lock.lock()
        now += seconds
        let ready = sleepers.filter { $0.deadline <= now }
        sleepers.removeAll { $0.deadline <= now }
        lock.unlock()
        for sleeper in ready { sleeper.continuation.resume() }
    }

    var pending: Int {
        lock.lock(); defer { lock.unlock() }
        return sleepers.count
    }
}

actor Collector {
    private var values: [AudioCaptureEvent] = []

    func run(_ stream: AsyncStream<AudioCaptureEvent>) async {
        for await event in stream { values.append(event) }
    }

    func snapshot() -> [AudioCaptureEvent] { values }
    func has(_ predicate: (AudioCaptureEvent) -> Bool) -> Bool { values.contains(where: predicate) }
}

final class FakeRecognition: AudioRecognitionSink, @unchecked Sendable {
    private let lock = NSLock()
    private var requestID: UUID?
    private var accepted = 0
    private var cancelled = 0
    private var text = ""
    let events: AsyncStream<RecognitionEvent>
    private let continuation: AsyncStream<RecognitionEvent>.Continuation

    init(text: String) {
        self.text = text
        let pair = AsyncStream.makeStream(of: RecognitionEvent.self,
                                          bufferingPolicy: .bufferingNewest(32))
        events = pair.stream
        continuation = pair.continuation
    }

    func begin(requestID: UUID) async {
        lock.lock(); defer { lock.unlock() }
        self.requestID = requestID
        accepted = 0
    }

    func accept(_ frame: AudioFrame, requestID: UUID) async {
        lock.lock()
        guard self.requestID == requestID else { lock.unlock(); return }
        accepted += 1
        let revision = UInt64(accepted)
        lock.unlock()
        continuation.yield(.partial(TranscriptEvent(
            requestID: requestID, segmentID: UUID(), revision: revision,
            isFinal: false, text: "частично", startTime: 0, endTime: 0)))
    }

    func finish(requestID: UUID) async -> String? {
        lock.lock(); defer { lock.unlock() }
        guard self.requestID == requestID else { return nil }
        return text.isEmpty ? nil : text
    }

    func cancel(requestID: UUID) async {
        lock.lock(); defer { lock.unlock() }
        cancelled += 1
    }

    func snapshot() -> (accepted: Int, cancelled: Int) {
        lock.lock(); defer { lock.unlock() }
        return (accepted, cancelled)
    }
}

var failures = 0
var passes = 0

func check(_ name: String, _ condition: Bool) {
    if condition {
        passes += 1
        print("PASS \(name)")
    } else {
        failures += 1
        print("FAIL \(name)")
    }
}

func settle() async {
    try? await Task.sleep(nanoseconds: 40_000_000)
}

func makeSession(port: FakePort, clock: FakeClock = FakeClock(),
                 deadline: TimeInterval = 300) -> (AudioCaptureSession, Collector) {
    let session = AudioCaptureSession(port: port, clock: clock,
                                      deadlineSeconds: deadline,
                                      warningSeconds: 15,
                                      finalizationTimeout: 2)
    let collector = Collector()
    Task { await collector.run(session.events) }
    return (session, collector)
}

func transcript(_ requestID: UUID, text: String = "привет",
                revision: UInt64 = 1, final: Bool = true) -> TranscriptEvent {
    TranscriptEvent(requestID: requestID, segmentID: UUID(), revision: revision,
                    isFinal: final, text: text, startTime: 0, endTime: 1)
}

@main
struct A1VoiceCaptureChecks {
    static func main() async {
        // No capture before an explicit user action.
        do {
            let port = FakePort()
            let (session, _) = makeSession(port: port)
            await settle()
            check("idle starts with no capture", await session.state == .idle)
            check("no port start before gesture", port.snapshot().starts == 0)
            await session.shutdown()
        }

        // Denied permission: no engine start, terminal error.
        do {
            let port = FakePort()
            port.setAuthorization(.denied)
            let (session, collector) = makeSession(port: port)
            let id = await session.start(owner: .dictation)
            await settle()
            check("denied permission returns nil", id == nil)
            check("denied state", await session.state == .error(.permissionDenied))
            check("denied does not start port", port.snapshot().starts == 0)
            check("denied event emitted", await collector.has {
                if case .failure(.permissionDenied) = $0 { return true }; return false
            })
            await session.shutdown()
        }

        // notDetermined may request once, then deny.
        do {
            let port = FakePort()
            port.setAuthorization(.notDetermined, requestResult: .denied)
            let (session, _) = makeSession(port: port)
            let id = await session.start(owner: .dictation)
            await settle()
            check("notDetermined requests permission once", port.snapshot().permissionRequests == 1)
            check("notDetermined denied returns nil", id == nil)
            check("notDetermined denied state", await session.state == .error(.permissionDenied))
            check("notDetermined denied does not start port", port.snapshot().starts == 0)
            await session.shutdown()
        }

        // Authorized start and one-owner conflict.
        do {
            let port = FakePort()
            let (session, collector) = makeSession(port: port)
            let first = await session.start(owner: .dictation)
            let second = await session.start(owner: .lecture)
            await settle()
            check("first start returns requestID", first != nil)
            check("second owner rejected", second == nil)
            check("only one port start", port.snapshot().starts == 1)
            check("first capture remains recording", await session.state == .recording)
            check("conflict event emitted", await collector.has {
                if case .conflict(.lecture) = $0 { return true }; return false
            })
            await session.cancel()
        }

        // Lock, stop and finalization.
        do {
            let port = FakePort()
            let (session, collector) = makeSession(port: port)
            let id = await session.start(owner: .dictation)!
            await session.lock()
            check("lock enters locked state", await session.state == .locked)
            await session.stop()
            await settle()
            check("stop enters finalizing", await session.state == .finalizing)
            check("stop called on port", port.snapshot().stops == 1)
            port.emit(.final(transcript(id, text: "финальный")))
            await settle()
            check("final returns idle", await session.state == .idle)
            check("final event emitted", await collector.has {
                if case .final(let event) = $0 { return event.text == "финальный" }
                return false
            })
            await session.shutdown()
        }

        // Cancel discards hypotheses and ignores late callbacks.
        do {
            let port = FakePort()
            let (session, collector) = makeSession(port: port)
            let id = await session.start(owner: .dictation)!
            port.emit(.partial(transcript(id, text: "частичный", revision: 1, final: false)))
            await settle()
            await session.cancel()
            await settle()
            check("cancel returns idle", await session.state == .idle)
            check("cancel called on port", port.snapshot().cancels == 1)
            port.emit(.partial(transcript(id, text: "поздний", revision: 2, final: false)))
            port.emit(.final(transcript(id, text: "поздний финал")))
            await settle()
            check("cancel ignores late final", await session.state == .idle)
            check("cancel does not emit late final", await collector.has {
                if case .final = $0 { return true }; return false
            } == false)
            check("cancel event emitted", await collector.has {
                if case .cancelled = $0 { return true }; return false
            })
            await session.shutdown()
        }

        // Interruption, unplug and revoked permission stop capture.
        for (name, event, failure) in [
            ("interruption", AudioInputEvent.interrupted, CaptureFailure.interrupted),
            ("device unplug", .deviceUnavailable, .deviceUnavailable),
            ("permission revoked", .permissionRevoked, .permissionRevoked),
        ] {
            let port = FakePort()
            let (session, _) = makeSession(port: port)
            _ = await session.start(owner: .dictation)
            port.emit(event)
            await settle()
            check("\(name) stops capture", await session.state == .error(failure))
            check("\(name) cancels port", port.snapshot().cancels == 1)
            await session.shutdown()
        }

        // Deadline warning and automatic finalization.
        do {
            let port = FakePort()
            let clock = FakeClock()
            let (session, collector) = makeSession(port: port, clock: clock)
            let id = await session.start(owner: .dictation)!
            clock.advance(seconds: 285)
            await settle()
            check("deadline warning emitted", await collector.has {
                if case .deadlineWarning(let remaining) = $0 { return remaining == 15 }
                return false
            })
            check("still recording after warning", await session.state == .recording)
            clock.advance(seconds: 15)
            await settle()
            check("deadline enters finalizing", await session.state == .finalizing)
            check("deadline calls stop", port.snapshot().stops == 1)
            port.emit(.final(transcript(id, text: "до дедлайна")))
            await settle()
            check("deadline final returns idle", await session.state == .idle)
            await session.shutdown()
        }

        // Finalization timeout is honest, not a fake final.
        do {
            let port = FakePort()
            let clock = FakeClock()
            let (session, _) = makeSession(port: port, clock: clock)
            _ = await session.start(owner: .dictation)
            await session.stop()
            await settle()
            check("finalization starts", await session.state == .finalizing)
            clock.advance(seconds: 2)
            await settle()
            check("finalization timeout errors", await session.state == .error(.finalizationTimedOut))
            check("finalization timeout cancels port", port.snapshot().cancels == 1)
            await session.shutdown()
        }

        // Stale request ID cannot affect the active request.
        do {
            let port = FakePort()
            let (session, _) = makeSession(port: port)
            let id = await session.start(owner: .dictation)!
            port.emit(.final(transcript(UUID(), text: "чужой")))
            await settle()
            check("stale final ignored", await session.state == .recording)
            port.emit(.final(transcript(id, text: "свой")))
            await settle()
            check("matching final accepted", await session.state == .idle)
            await session.shutdown()
        }

        // Shutdown stops the worker and drops late events.
        do {
            let port = FakePort()
            let (session, _) = makeSession(port: port)
            let id = await session.start(owner: .dictation)!
            await session.shutdown()
            await settle()
            check("shutdown returns idle", await session.state == .idle)
            check("shutdown cancels port", port.snapshot().cancels == 1)
            port.emit(.final(transcript(id, text: "после выхода")))
            await settle()
            check("shutdown ignores late final", await session.state == .idle)
        }

        // Recognition sink integration: frames in, partials out, final on stop.
        do {
            let port = FakePort()
            let recognition = FakeRecognition(text: "итоговый текст")
            let session = AudioCaptureSession(port: port, recognition: recognition,
                                              deadlineSeconds: 300,
                                              warningSeconds: 15,
                                              finalizationTimeout: 2)
            let collector = Collector()
            Task { await collector.run(session.events) }
            _ = await session.start(owner: .dictation)
            port.emit(.frame(AudioFrame(samples: [1, 2, 3], sampleRate: 16_000,
                                        timestamp: 0)))
            await settle()
            check("recognition receives frame", recognition.snapshot().accepted == 1)
            check("recognition partial reaches session", await collector.has {
                if case .partial(let event) = $0 { return event.text == "частично" }
                return false
            })
            await session.stop()
            await settle()
            check("recognition final returns idle", await session.state == .idle)
            check("recognition final text emitted", await collector.has {
                if case .final(let event) = $0 { return event.text == "итоговый текст" }
                return false
            })
            await session.shutdown()
        }

        print("A1 capture checks: \(passes) PASS, \(failures) FAIL")
        if failures > 0 { exit(1) }
    }
}
