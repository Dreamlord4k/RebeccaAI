import AVFoundation
import Foundation
import RebeccAICore

enum AudioCaptureAdapterError: Error {
    case alreadyRunning
    case engineUnavailable
}

/// One AVAudioEngine adapter for the Core AudioCaptureSession. The engine exists
/// only while a capture is active: on stop/cancel it is stopped and released so
/// Bluetooth headsets can leave HFP and return to normal output quality.
final class AudioCaptureAdapter: AudioCapturePort, @unchecked Sendable {
    private var engine: AVAudioEngine?
    private let stateLock = NSLock()
    private var running = false
    private var startedAtUptime: TimeInterval = 0
    private var tapInstalled = false
    private var frameCount = 0
    private var activeGeneration: UInt64 = 0
    private var activeRequestID: UUID?
    private var dropped = 0
    private var observer: NSObjectProtocol?
    private let stream: AsyncStream<AudioInputEvent>
    private let continuation: AsyncStream<AudioInputEvent>.Continuation

    init() {
        let pair = AsyncStream.makeStream(of: AudioInputEvent.self,
                                          bufferingPolicy: .bufferingNewest(1024))
        stream = pair.stream
        continuation = pair.continuation
    }

    deinit {
        stopEngine()
    }

    func authorization() async -> MicrophoneAuthorization {
        map(AVCaptureDevice.authorizationStatus(for: .audio))
    }

    func requestAuthorization() async -> MicrophoneAuthorization {
        let current = AVCaptureDevice.authorizationStatus(for: .audio)
        guard current == .notDetermined else { return map(current) }
        return await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted ? .authorized : .denied)
            }
        }
    }

    func start(requestID: UUID, owner: CaptureOwner) async throws {
        guard stateLock.withLock({
            if running { return false }
            running = true
            tapInstalled = false
            activeRequestID = requestID
            dropped = 0
            frameCount = 0
            engine = nil
            return true
        }) else {
            throw AudioCaptureAdapterError.alreadyRunning
        }

        var lastFailure: String?
        // A Bluetooth route may take several seconds to expose a usable input
        // after the previous capture released it. Wait for real frames instead
        // of asking the user to pause manually.
        for attempt in 0..<10 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            guard stateLock.withLock({
                running && activeRequestID == requestID
            }) else {
                throw CancellationError()
            }
            let generation = stateLock.withLock { () -> UInt64 in
                activeGeneration &+= 1
                frameCount = 0
                return activeGeneration
            }
            let engine = AVAudioEngine()
            var tapWasInstalled = false
            do {
                try configureAndStart(engine, tapWasInstalled: &tapWasInstalled,
                                      generation: generation)
                let gotFrames = await waitForFrames(generation: generation,
                                                    timeout: 1.0)
                guard gotFrames else {
                    cleanup(engine, removeTap: tapWasInstalled)
                    lastFailure = "no audio frames"
                    continue
                }
                guard stateLock.withLock({
                    running && activeRequestID == requestID
                }) else {
                    cleanup(engine, removeTap: tapWasInstalled)
                    throw CancellationError()
                }
                stateLock.withLock {
                    self.engine = engine
                    tapInstalled = true
                    startedAtUptime = ProcessInfo.processInfo.systemUptime
                }
                observer = NotificationCenter.default.addObserver(
                    forName: .AVAudioEngineConfigurationChange,
                    object: engine,
                    queue: .main
                ) { [weak self] _ in
                    guard let self else { return }
                    let snapshot = self.stateLock.withLock {
                        (self.running, self.startedAtUptime)
                    }
                    guard snapshot.0 else { return }
                    // Starting an input on a Bluetooth headset commonly emits
                    // a configuration change while the route settles. Ignore
                    // the first two seconds; only a stopped engine is a real
                    // interruption after that.
                    if ProcessInfo.processInfo.systemUptime - snapshot.1 < 2.0 {
                        return
                    }
                    guard !engine.isRunning else { return }
                    self.emit(.interrupted)
                }
                return
            } catch is CancellationError {
                cleanup(engine, removeTap: tapWasInstalled)
                throw CancellationError()
            } catch {
                lastFailure = String(describing: error)
                cleanup(engine, removeTap: tapWasInstalled)
            }
        }

        stateLock.withLock {
            running = false
            activeRequestID = nil
            engine = nil
            tapInstalled = false
        }
        _ = lastFailure
        throw AudioCaptureAdapterError.engineUnavailable
    }

    private func waitForFrames(generation: UInt64, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let state = stateLock.withLock {
                (running, activeGeneration, frameCount)
            }
            if state.0 && state.1 == generation && state.2 > 0 { return true }
            if !state.0 || state.1 != generation { return false }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }

    private func configureAndStart(_ engine: AVAudioEngine,
                                  tapWasInstalled: inout Bool,
                                  generation: UInt64) throws {
        let input = engine.inputNode
        let format = input.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioCaptureAdapterError.engineUnavailable
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.consume(buffer, generation: generation)
        }
        tapWasInstalled = true
        engine.prepare()
        try engine.start()
    }

    private func cleanup(_ engine: AVAudioEngine, removeTap: Bool) {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        if removeTap {
            engine.inputNode.removeTap(onBus: 0)
        }
        engine.stop()
        engine.reset()
    }

    func stop(requestID: UUID) async {
        stopEngine(expectedRequestID: requestID)
    }

    func cancel(requestID: UUID) async {
        stopEngine(expectedRequestID: requestID)
    }

    func events() -> AsyncStream<AudioInputEvent> { stream }

    var droppedFrames: Int {
        stateLock.withLock { dropped }
    }

    func shutdown() {
        stopEngine()
        continuation.finish()
    }

    private func consume(_ buffer: AVAudioPCMBuffer, generation: UInt64) {
        guard stateLock.withLock({
            running && generation == activeGeneration
        }),
              let channels = buffer.floatChannelData, buffer.format.channelCount > 0 else {
            return
        }
        stateLock.withLock { frameCount += 1 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        let samples = channels[0]
        var sum: Float = 0
        for index in 0..<count {
            let value = samples[index]
            sum += value * value
        }
        let level = min(1, max(0, sqrt(sum / Float(count)) * 8))
        emit(.level(level))
        var pcm = [Int16](repeating: 0, count: count)
        for index in 0..<count {
            pcm[index] = Int16(max(-1, min(1, samples[index])) * 32767)
        }
        let result = continuation.yield(.frame(AudioFrame(
            samples: pcm,
            sampleRate: Int(buffer.format.sampleRate),
            timestamp: ProcessInfo.processInfo.systemUptime)))
        if case .dropped = result {
            stateLock.withLock { dropped += 1 }
        }
    }

    private func stopEngine(expectedRequestID: UUID? = nil) {
        var engineToStop: AVAudioEngine?
        var shouldRemoveTap = false
        stateLock.withLock {
            if let expectedRequestID, activeRequestID != expectedRequestID {
                return
            }
            engineToStop = engine
            engine = nil
            shouldRemoveTap = tapInstalled
            tapInstalled = false
            running = false
            activeRequestID = nil
            activeGeneration &+= 1
        }
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        guard let engineToStop else { return }
        if shouldRemoveTap {
            engineToStop.inputNode.removeTap(onBus: 0)
        }
        engineToStop.stop()
        engineToStop.reset()
    }

    private func map(_ status: AVAuthorizationStatus) -> MicrophoneAuthorization {
        switch status {
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    private func emit(_ event: AudioInputEvent) {
        continuation.yield(event)
    }
}
