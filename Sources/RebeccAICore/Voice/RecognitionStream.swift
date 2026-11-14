import Foundation

/// One finished or growing audio segment handed to an ASR adapter. Adapters may
/// use a local file/process internally, but Core only sees text.
public protocol SegmentRecognizer: Sendable {
    func recognize(samples: [Int16], sampleRate: Int,
                   requestID: UUID, segmentID: UUID) async throws -> String
    func cancel() async
}

public enum RecognitionEvent: Sendable, Equatable {
    case partial(TranscriptEvent)
    case failure(CaptureFailure)
}

public protocol AudioRecognitionSink: Sendable {
    func begin(requestID: UUID) async
    func accept(_ frame: AudioFrame, requestID: UUID) async
    func finish(requestID: UUID) async -> String?
    func cancel(requestID: UUID) async
    var events: AsyncStream<RecognitionEvent> { get }
}

/// Core VAD/segment pipeline. A growing segment is re-recognized periodically;
/// the UI replaces that segment by revision, so words are never appended twice.
public actor RecognitionStream: AudioRecognitionSink {
    public nonisolated let events: AsyncStream<RecognitionEvent>

    private let recognizer: any SegmentRecognizer
    private let targetSampleRate: Int
    private let partialInterval: TimeInterval
    private let silenceEnd: TimeInterval
    private let minSpeech: TimeInterval
    private let maxSegment: TimeInterval
    private let continuation: AsyncStream<RecognitionEvent>.Continuation

    private var requestID: UUID?
    private var segmentID: UUID?
    private var segmentGeneration: UInt64 = 0
    private var revision: UInt64 = 0
    private var buffer: [Int16] = []
    private var deferred: [Int16] = []
    private var finishedText = ""
    private var speaking = false
    private var finishing = false
    private var finalizingSegment = false
    private var noiseFloor: Double = 0
    private var calibrationSamples = 0
    private var silenceSamples = 0
    private var lastPartialSample = 0
    private var sampleClock = 0
    private var partialTask: Task<Void, Never>?
    private var finalizeTask: Task<Void, Never>?

    public init(recognizer: any SegmentRecognizer,
                targetSampleRate: Int = 16_000,
                partialInterval: TimeInterval = 1.0,
                silenceEnd: TimeInterval = 0.6,
                minSpeech: TimeInterval = 0.15,
                maxSegment: TimeInterval = 30) {
        self.recognizer = recognizer
        self.targetSampleRate = targetSampleRate
        self.partialInterval = partialInterval
        self.silenceEnd = silenceEnd
        self.minSpeech = minSpeech
        self.maxSegment = maxSegment
        let pair = AsyncStream.makeStream(
            of: RecognitionEvent.self,
            bufferingPolicy: .bufferingNewest(128)
        )
        self.events = pair.stream
        self.continuation = pair.continuation
    }

    public func begin(requestID: UUID) async {
        partialTask?.cancel()
        finalizeTask?.cancel()
        partialTask = nil
        finalizeTask = nil
        self.requestID = requestID
        segmentID = nil
        segmentGeneration &+= 1
        revision = 0
        buffer.removeAll(keepingCapacity: true)
        deferred.removeAll(keepingCapacity: true)
        finishedText = ""
        speaking = false
        finishing = false
        finalizingSegment = false
        noiseFloor = 0
        calibrationSamples = Int(0.3 * Double(targetSampleRate))
        silenceSamples = 0
        lastPartialSample = 0
        sampleClock = 0
    }

    public func accept(_ frame: AudioFrame, requestID: UUID) async {
        guard self.requestID == requestID, !finishing else { return }
        let converted = resample(frame.samples, from: frame.sampleRate,
                                 to: targetSampleRate)
        guard !converted.isEmpty else { return }
        sampleClock += converted.count
        if finalizingSegment {
            // Keep audio that arrives while the previous segment is being
            // recognized; it becomes the next segment instead of being dropped.
            deferred.append(contentsOf: converted)
            return
        }
        let rms = rootMeanSquare(converted)
        let zcr = zeroCrossingRate(converted)
        if calibrationSamples > 0 {
            let calibrationThreshold = max(180, noiseFloor * 1.8)
            if speechLike(rms: rms, zcr: zcr, threshold: calibrationThreshold) {
                calibrationSamples = 0
            } else {
                noiseFloor = noiseFloor == 0 ? rms : min(noiseFloor, rms)
                calibrationSamples = max(0, calibrationSamples - converted.count)
                return
            }
        }
        let threshold = max(180, noiseFloor * 1.8)
        if !speaking {
            if !speechLike(rms: rms, zcr: zcr, threshold: threshold) {
                noiseFloor = noiseFloor * 0.9 + rms * 0.1
                return
            }
            speaking = true
            segmentID = UUID()
            revision = 0
            buffer.removeAll(keepingCapacity: true)
            silenceSamples = 0
            lastPartialSample = sampleClock
        }
        buffer.append(contentsOf: converted)
        if rms <= threshold {
            silenceSamples += converted.count
        } else {
            silenceSamples = 0
        }
        if silenceSamples >= Int(silenceEnd * Double(targetSampleRate)) {
            startFinalize()
            return
        }
        if buffer.count >= Int(maxSegment * Double(targetSampleRate)) {
            startFinalize()
            return
        }
        if sampleClock - lastPartialSample >=
            Int(partialInterval * Double(targetSampleRate)) {
            schedulePartial()
        }
    }

    public func finish(requestID: UUID) async -> String? {
        guard self.requestID == requestID else { return nil }
        finishing = true
        if let partialTask {
            _ = await partialTask.value
            self.partialTask = nil
        }
        if let finalizeTask {
            _ = await finalizeTask.value
            self.finalizeTask = nil
        }
        mergeDeferredIfSpeech()
        if speaking || !buffer.isEmpty {
            if segmentID == nil { segmentID = UUID() }
            segmentGeneration &+= 1
            await finalizeSegment(generation: segmentGeneration)
        }
        let text = finishedText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.requestID = nil
        segmentID = nil
        buffer.removeAll(keepingCapacity: true)
        deferred.removeAll(keepingCapacity: true)
        finishedText = ""
        speaking = false
        return text.isEmpty ? nil : text
    }

    public func cancel(requestID: UUID) async {
        guard self.requestID == requestID else { return }
        finishing = true
        partialTask?.cancel()
        finalizeTask?.cancel()
        partialTask = nil
        finalizeTask = nil
        await recognizer.cancel()
        self.requestID = nil
        segmentID = nil
        segmentGeneration &+= 1
        buffer.removeAll(keepingCapacity: true)
        deferred.removeAll(keepingCapacity: true)
        finishedText = ""
        speaking = false
        finalizingSegment = false
    }

    private func startFinalize() {
        guard finalizeTask == nil, !finalizingSegment else { return }
        finalizingSegment = true
        segmentGeneration &+= 1
        let generation = segmentGeneration
        finalizeTask = Task { [weak self] in
            guard let self else { return }
            await self.finalizeSegment(generation: generation)
            await self.completeFinalizeTask(generation: generation)
        }
    }

    private func completeFinalizeTask(generation: UInt64) {
        finalizeTask = nil
        guard generation == segmentGeneration else {
            finalizingSegment = false
            return
        }
        finalizingSegment = false
        if !finishing {
            mergeDeferredIfSpeech()
            if buffer.isEmpty {
                speaking = false
                segmentID = nil
            }
        }
    }

    /// Audio that arrived during finalization is only a new segment if it
    /// actually contains speech; otherwise it is discarded instead of being
    /// recognized as a hallucinated final segment.
    private func mergeDeferredIfSpeech() {
        guard !deferred.isEmpty else { return }
        let threshold = max(700, noiseFloor * 3.5)
        var containsSpeech = false
        let frame = max(1, targetSampleRate / 50)
        var index = 0
        while index < deferred.count {
            let end = min(index + frame, deferred.count)
            if rootMeanSquare(Array(deferred[index..<end])) > threshold {
                containsSpeech = true
                break
            }
            index = end
        }
        if containsSpeech {
            buffer.append(contentsOf: deferred)
            speaking = true
            segmentID = UUID()
            silenceSamples = 0
            lastPartialSample = sampleClock
        }
        deferred.removeAll(keepingCapacity: true)
    }

    private func finalizeSegment(generation: UInt64) async {
        guard let requestID, let segmentID, !buffer.isEmpty else { return }
        let samples = buffer
        let duration = Double(samples.count) / Double(targetSampleRate)
        buffer.removeAll(keepingCapacity: true)
        if let partialTask {
            _ = await partialTask.value
            self.partialTask = nil
        }
        if duration >= minSpeech {
            do {
                let text = try await recognizer.recognize(
                    samples: samples, sampleRate: targetSampleRate,
                    requestID: requestID, segmentID: segmentID)
                guard self.requestID == requestID,
                      self.segmentGeneration == generation else { return }
                appendFinished(text)
            } catch {
                guard self.requestID == requestID,
                      self.segmentGeneration == generation else { return }
                continuation.yield(.failure(.engineUnavailable))
            }
        }
        guard self.requestID == requestID,
              self.segmentGeneration == generation else { return }
        lastPartialSample = sampleClock
        if !finishedText.isEmpty {
            emitPartial(finishedText, segmentID: segmentID)
        }
        self.segmentID = nil
    }

    private func schedulePartial() {
        guard partialTask == nil, !finalizingSegment, !finishing,
              let requestID, let segmentID else { return }
        let snapshot = buffer
        guard !snapshot.isEmpty else { return }
        lastPartialSample = sampleClock
        let recognizer = self.recognizer
        let targetRate = self.targetSampleRate
        let generation = segmentGeneration
        partialTask = Task { [weak self] in
            guard let self else { return }
            var text: String?
            do {
                text = try await recognizer.recognize(
                    samples: snapshot, sampleRate: targetRate,
                    requestID: requestID, segmentID: segmentID)
            } catch {
                await self.failPartial(generation: generation)
                return
            }
            await self.completePartial(text: text, segmentID: segmentID,
                                       generation: generation)
        }
    }

    private func completePartial(text: String?, segmentID: UUID,
                                 generation: UInt64) {
        partialTask = nil
        guard generation == segmentGeneration,
              self.segmentID == segmentID,
              speaking, !finishing else { return }
        guard let text, !text.isEmpty else { return }
        emitPartial(join(finishedText, text), segmentID: segmentID)
    }

    private func failPartial(generation: UInt64) {
        partialTask = nil
        guard generation == segmentGeneration, !finishing else { return }
        continuation.yield(.failure(.engineUnavailable))
    }

    private func appendFinished(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        finishedText = join(finishedText, trimmed)
    }

    private func emitPartial(_ text: String, segmentID: UUID) {
        guard let requestID else { return }
        revision += 1
        continuation.yield(.partial(TranscriptEvent(
            requestID: requestID,
            segmentID: segmentID,
            revision: revision,
            isFinal: false,
            text: text,
            startTime: 0,
            endTime: Double(sampleClock) / Double(targetSampleRate)
        )))
    }

    private func join(_ left: String, _ right: String) -> String {
        if left.isEmpty { return right }
        if right.isEmpty { return left }
        return left + " " + right
    }

    private func rootMeanSquare(_ samples: [Int16]) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(0.0) { $0 + Double($1) * Double($1) }
        return sqrt(sum / Double(samples.count))
    }

    private func zeroCrossingRate(_ samples: [Int16]) -> Double {
        guard samples.count > 1 else { return 0 }
        var crossings = 0
        for index in 1..<samples.count {
            if (samples[index - 1] < 0) != (samples[index] < 0) {
                crossings += 1
            }
        }
        return Double(crossings) / Double(samples.count - 1)
    }

    /// Energy alone confuses white noise with quiet speech. Voiced speech has
    /// a low zero-crossing rate; noise is broadband. Loud energy may still pass.
    private func speechLike(rms: Double, zcr: Double, threshold: Double) -> Bool {
        guard rms > threshold else { return false }
        return zcr < 0.30 || rms > threshold * 2.5
    }

    private func resample(_ samples: [Int16], from source: Int, to target: Int) -> [Int16] {
        guard source > 0, target > 0, !samples.isEmpty else { return [] }
        if source == target { return samples }
        let ratio = Double(source) / Double(target)
        let count = Int(Double(samples.count) / ratio)
        guard count > 0 else { return [] }
        var output = [Int16]()
        output.reserveCapacity(count)
        for index in 0..<count {
            let position = Double(index) * ratio
            let lower = min(Int(position), samples.count - 1)
            let upper = min(lower + 1, samples.count - 1)
            let fraction = position - Double(lower)
            let value = Double(samples[lower]) +
                (Double(samples[upper]) - Double(samples[lower])) * fraction
            output.append(Int16(max(-32768, min(32767, value))))
        }
        return output
    }
}
