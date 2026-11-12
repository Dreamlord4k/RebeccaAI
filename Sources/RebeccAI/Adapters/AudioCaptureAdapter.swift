import AVFoundation
import Foundation
import RebeccAICore

enum AudioCaptureAdapterError: Error {
    case alreadyRunning
    case engineUnavailable
}

/// One AVAudioEngine adapter for the Core AudioCaptureSession. It emits level
/// and PCM frames only while a request is running; recognition lives in A1.03.
final class AudioCaptureAdapter: AudioCapturePort, @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let stateLock = NSLock()
    private var running = false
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
            activeRequestID = requestID
            dropped = 0
            return true
        }) else {
            throw AudioCaptureAdapterError.alreadyRunning
        }
        let input = engine.inputNode
        let format = input.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            stateLock.withLock { running = false }
            throw AudioCaptureAdapterError.engineUnavailable
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.consume(buffer)
        }
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.stateLock.withLock({ self.running }) else { return }
            self.emit(.interrupted)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            stopEngine()
            throw AudioCaptureAdapterError.engineUnavailable
        }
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

    private func consume(_ buffer: AVAudioPCMBuffer) {
        guard stateLock.withLock({ running }),
              let channels = buffer.floatChannelData, buffer.format.channelCount > 0 else {
            return
        }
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
        let wasRunning = stateLock.withLock { () -> Bool in
            if let expectedRequestID, activeRequestID != expectedRequestID {
                return false
            }
            let previous = running
            running = false
            activeRequestID = nil
            return previous
        }
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        guard wasRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        engine.reset()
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
