import Foundation

public enum CaptureOwner: String, Sendable, Equatable {
    case dictation
    case lecture
}

public enum MicrophoneAuthorization: String, Sendable, Equatable {
    case notDetermined
    case denied
    case restricted
    case authorized

    public var isAuthorized: Bool { self == .authorized }
}

public enum CaptureFailure: String, Sendable, Equatable {
    case permissionDenied
    case permissionRestricted
    case permissionRevoked
    case deviceUnavailable
    case interrupted
    case deadlineExceeded
    case finalizationTimedOut
    case engineUnavailable
    case microphoneUnavailable
    case cancelled
}

public enum AudioCaptureState: Sendable, Equatable {
    case idle
    case requestingPermission
    case recording
    case locked
    case finalizing
    case error(CaptureFailure)
}

public enum AudioCaptureEvent: Sendable, Equatable {
    case stateChanged(AudioCaptureState)
    case requestStarted(UUID)
    case level(Float)
    case partial(TranscriptEvent)
    case final(TranscriptEvent)
    case failure(CaptureFailure)
    case conflict(CaptureOwner)
    case deadlineWarning(secondsRemaining: TimeInterval)
    case deadlineReached
    case cancelled
    case overflow(droppedFrames: Int)
}

public enum AudioInputEvent: Sendable, Equatable {
    case level(Float)
    case frame(AudioFrame)
    case partial(TranscriptEvent)
    case final(TranscriptEvent)
    case failure(CaptureFailure)
    case interrupted
    case deviceUnavailable
    case permissionRevoked
}

/// OS adapter port. Core owns the state machine; the adapter owns AppKit/AVFoundation.
public protocol AudioCapturePort: Sendable {
    func authorization() async -> MicrophoneAuthorization
    func requestAuthorization() async -> MicrophoneAuthorization
    func start(requestID: UUID, owner: CaptureOwner) async throws
    func stop(requestID: UUID) async
    func cancel(requestID: UUID) async
    func events() -> AsyncStream<AudioInputEvent>
    var droppedFrames: Int { get }
}

public extension AudioCapturePort {
    var droppedFrames: Int { 0 }
}

public protocol CaptureClock: Sendable {
    func sleep(seconds: TimeInterval) async throws
}

public struct SystemCaptureClock: CaptureClock {
    public init() {}
    public func sleep(seconds: TimeInterval) async throws {
        guard seconds > 0 else { return }
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// The only microphone owner. A second owner is rejected; every callback is
/// checked against the active request ID. Core never stores audio.
public actor AudioCaptureSession {
    public private(set) var state: AudioCaptureState = .idle
    public private(set) var activeRequestID: UUID?
    public private(set) var activeOwner: CaptureOwner?
    public nonisolated let events: AsyncStream<AudioCaptureEvent>

    private let port: any AudioCapturePort
    private let recognition: (any AudioRecognitionSink)?
    private let clock: any CaptureClock
    private let deadlineSeconds: TimeInterval
    private let warningSeconds: TimeInterval
    private let finalizationTimeout: TimeInterval
    private let continuation: AsyncStream<AudioCaptureEvent>.Continuation
    private var eventTask: Task<Void, Never>?
    private var recognitionTask: Task<Void, Never>?
    private var deadlineTask: Task<Void, Never>?
    private var finalizationTask: Task<Void, Never>?
    private var cancelled = false
    private var lastDroppedFrames = 0

    public init(port: any AudioCapturePort,
                recognition: (any AudioRecognitionSink)? = nil,
                clock: any CaptureClock = SystemCaptureClock(),
                deadlineSeconds: TimeInterval = 300,
                warningSeconds: TimeInterval = 15,
                finalizationTimeout: TimeInterval = 2) {
        self.port = port
        self.recognition = recognition
        self.clock = clock
        self.deadlineSeconds = deadlineSeconds
        self.warningSeconds = warningSeconds
        self.finalizationTimeout = finalizationTimeout
        let pair = AsyncStream.makeStream(
            of: AudioCaptureEvent.self,
            bufferingPolicy: .bufferingNewest(256)
        )
        self.events = pair.stream
        self.continuation = pair.continuation
    }

    public var isActive: Bool { activeRequestID != nil }

    /// Clear a terminal error so the user can try again. Never starts capture.
    public func reset() {
        guard activeRequestID == nil else { return }
        setState(.idle)
    }

    @discardableResult
    public func start(owner: CaptureOwner) async -> UUID? {
        guard state == .idle else {
            emit(.conflict(owner))
            return nil
        }
        let requestID = UUID()
        activeRequestID = requestID
        activeOwner = owner
        cancelled = false
        lastDroppedFrames = 0
        startEventTaskIfNeeded()
        setState(.requestingPermission)

        var authorization = await port.authorization()
        if authorization == .notDetermined {
            authorization = await port.requestAuthorization()
        }
        guard activeRequestID == requestID, !cancelled else { return nil }
        guard authorization.isAuthorized else {
            let failure: CaptureFailure = authorization == .restricted
                ? .permissionRestricted : .permissionDenied
            fail(failure)
            return nil
        }

        do {
            try await port.start(requestID: requestID, owner: owner)
        } catch {
            fail(.microphoneUnavailable)
            return nil
        }
        guard activeRequestID == requestID, !cancelled else {
            await port.cancel(requestID: requestID)
            return nil
        }
        await recognition?.begin(requestID: requestID)
        setState(.recording)
        emit(.requestStarted(requestID))
        startDeadline(for: requestID)
        return requestID
    }

    /// Drag-up lock. Release after this no longer stops capture.
    public func lock() {
        guard state == .recording, activeRequestID != nil else { return }
        setState(.locked)
    }

    /// Release/stop: finalize the current request. Final text comes from the port.
    public func stop() async {
        guard let requestID = activeRequestID,
              state == .recording || state == .locked else { return }
        await beginFinalization(requestID: requestID)
    }

    /// Cancel: no text is inserted; late callbacks for this request are ignored.
    public func cancel() async {
        guard let requestID = activeRequestID else { return }
        cancelled = true
        deadlineTask?.cancel()
        finalizationTask?.cancel()
        activeRequestID = nil
        activeOwner = nil
        setState(.idle)
        emit(.cancelled)
        await recognition?.cancel(requestID: requestID)
        await port.cancel(requestID: requestID)
    }

    /// App termination: synchronous stop of audio and worker, no late events.
    public func shutdown() async {
        cancelled = true
        deadlineTask?.cancel()
        finalizationTask?.cancel()
        eventTask?.cancel()
        recognitionTask?.cancel()
        let requestID = activeRequestID
        activeRequestID = nil
        activeOwner = nil
        if let requestID {
            await recognition?.cancel(requestID: requestID)
            await port.cancel(requestID: requestID)
        }
        setState(.idle)
        continuation.finish()
    }

    private func startEventTaskIfNeeded() {
        guard eventTask == nil else { return }
        eventTask = Task { [weak self] in
            guard let self else { return }
            for await event in self.port.events() {
                await self.handle(event)
            }
        }
        if let recognition, recognitionTask == nil {
            recognitionTask = Task { [weak self] in
                guard let self else { return }
                for await event in recognition.events {
                    await self.handleRecognition(event)
                }
            }
        }
    }

    private func handle(_ event: AudioInputEvent) async {
        guard !cancelled, let requestID = activeRequestID else { return }
        let dropped = port.droppedFrames
        if dropped > lastDroppedFrames {
            lastDroppedFrames = dropped
            emit(.overflow(droppedFrames: dropped))
        }
        switch event {
        case .level(let value):
            emit(.level(value))
        case .frame(let frame):
            await recognition?.accept(frame, requestID: requestID)
        case .partial(let transcript):
            guard transcript.requestID == requestID else { return }
            emit(.partial(transcript))
        case .final(let transcript):
            guard transcript.requestID == requestID else { return }
            if recognition == nil {
                finish(requestID: requestID, transcript: transcript)
            }
        case .failure(let failure):
            fail(failure)
        case .interrupted:
            fail(.interrupted)
        case .deviceUnavailable:
            fail(.deviceUnavailable)
        case .permissionRevoked:
            fail(.permissionRevoked)
        }
    }

    private func handleRecognition(_ event: RecognitionEvent) {
        guard !cancelled, let requestID = activeRequestID else { return }
        switch event {
        case .partial(let transcript):
            guard transcript.requestID == requestID else { return }
            emit(.partial(transcript))
        case .failure(let failure):
            fail(failure)
        }
    }

    private func beginFinalization(requestID: UUID) async {
        guard activeRequestID == requestID else { return }
        setState(.finalizing)
        deadlineTask?.cancel()
        finalizationTask?.cancel()
        finalizationTask = Task { [weak self] in
            guard let self else { return }
            try? await self.clock.sleep(seconds: self.finalizationTimeout)
            if Task.isCancelled { return }
            await self.finalizationTimedOut(requestID: requestID)
        }
        await port.stop(requestID: requestID)
        guard let recognition else { return }
        let text = await recognition.finish(requestID: requestID)
        finalizationTask?.cancel()
        guard activeRequestID == requestID else { return }
        if let text, !text.isEmpty {
            let event = TranscriptEvent(requestID: requestID,
                                        segmentID: UUID(),
                                        revision: 0,
                                        isFinal: true,
                                        text: text,
                                        startTime: 0,
                                        endTime: 0)
            emit(.final(event))
        }
        activeRequestID = nil
        activeOwner = nil
        setState(.idle)
    }

    private func finish(requestID: UUID, transcript: TranscriptEvent) {
        guard activeRequestID == requestID else { return }
        deadlineTask?.cancel()
        finalizationTask?.cancel()
        activeRequestID = nil
        activeOwner = nil
        emit(.final(transcript))
        setState(.idle)
    }

    private func fail(_ failure: CaptureFailure) {
        guard let requestID = activeRequestID else { return }
        deadlineTask?.cancel()
        finalizationTask?.cancel()
        activeRequestID = nil
        activeOwner = nil
        setState(.error(failure))
        emit(.failure(failure))
        recognitionTask?.cancel()
        Task {
            await self.recognition?.cancel(requestID: requestID)
            await self.port.cancel(requestID: requestID)
        }
    }

    private func startDeadline(for requestID: UUID) {
        deadlineTask?.cancel()
        deadlineTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.clock.sleep(
                    seconds: max(0, self.deadlineSeconds - self.warningSeconds))
                if Task.isCancelled { return }
                await self.warnDeadline(requestID: requestID)
                try await self.clock.sleep(seconds: self.warningSeconds)
                if Task.isCancelled { return }
                await self.reachDeadline(requestID: requestID)
            } catch {
                return
            }
        }
    }

    private func warnDeadline(requestID: UUID) {
        guard activeRequestID == requestID,
              state == .recording || state == .locked else { return }
        emit(.deadlineWarning(secondsRemaining: warningSeconds))
    }

    private func reachDeadline(requestID: UUID) async {
        guard activeRequestID == requestID,
              state == .recording || state == .locked else { return }
        emit(.deadlineReached)
        await beginFinalization(requestID: requestID)
    }

    private func finalizationTimedOut(requestID: UUID) {
        guard activeRequestID == requestID else { return }
        fail(.finalizationTimedOut)
    }

    private func setState(_ newState: AudioCaptureState) {
        state = newState
        emit(.stateChanged(newState))
    }

    private func emit(_ event: AudioCaptureEvent) {
        continuation.yield(event)
    }
}
