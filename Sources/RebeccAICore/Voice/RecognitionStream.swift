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
    public let events: AsyncStream<RecognitionEvent>

    private let recognizer: any SegmentRecognizer
    private let targetSampleRate: Int
    private let partialInterval: TimeInterval
    private let silenceEnd: TimeInterval
    private let minSpeech: TimeInterval
    private let maxSegment: TimeInterval
    private let continuation: AsyncStream<RecognitionEvent>.Continuation

    private var requestID: UUID?
    private var segmentID: UUID?
    private var revision: UInt64 = 0
    private var buffer: [Int16] = []
    private var finishedText = ""
    private var speaking = false
    private var finishing = false
    private var noiseFloor: Double = 0
    private var silenceSamples = 0
    private var lastPartialSample = 0
    private var sampleClock = 0
    private var partialTask: Task<Void, Never>?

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
        partialTask = nil
        self.requestID = requestID
        segmentID = nil
        revision = 0
        buffer.removeAll(keepingCapacity: true)
        finishedText = ""
        speaking = false
        finishing = false
        noiseFloor = 0
        silenceSamples = 0
        lastPartialSample = 0
        sampleClock = 0
    }

    public func accept(_ frame: AudioFrame, requestID: UUID) async {
        guard self.requestID == requestID, !finishing else { return }
        let converted = resample(frame.samples, from: frame.sampleRate,
                                 to: targetSampleRate)
        guard !converted.isEmpty else { return }
        let rms = rootMeanSquare(converted)
        let threshold = max(300, noiseFloor * 3.5)
        if !speaking {
            if rms <= threshold {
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
        sampleClock += converted.count
        if rms <= threshold {
            silenceSamples += converted.count
        } else {
            silenceSamples = 0
        }
        if silenceSamples >= Int(silenceEnd * Double(targetSampleRate)) {
            await finalizeSegment()
            speaking = false
            return
        }
        if buffer.count >= Int(maxSegment * Double(targetSampleRate)) {
            await finalizeSegment()
            speaking = false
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
        if speaking || !buffer.isEmpty {
            await finalizeSegment()
        }
        let text = finishedText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.requestID = nil
        segmentID = nil
        buffer.removeAll(keepingCapacity: true)
        finishedText = ""
        speaking = false
        return text.isEmpty ? nil : text
    }

    public func cancel(requestID: UUID) async {
        guard self.requestID == requestID else { return }
        finishing = true
        partialTask?.cancel()
        partialTask = nil
        await recognizer.cancel()
        self.requestID = nil
        segmentID = nil
        buffer.removeAll(keepingCapacity: true)
        finishedText = ""
        speaking = false
    }

    private func finalizeSegment() async {
        guard let requestID, let segmentID, !buffer.isEmpty else { return }
        let samples = buffer
        let duration = Double(samples.count) / Double(targetSampleRate)
        buffer.removeAll(keepingCapacity: true)
        if duration >= minSpeech {
            do {
                let text = try await recognizer.recognize(
                    samples: samples, sampleRate: targetSampleRate,
                    requestID: requestID, segmentID: segmentID)
                appendFinished(text)
            } catch {
                continuation.yield(.failure(.engineUnavailable))
            }
        }
        lastPartialSample = sampleClock
        if !finishedText.isEmpty {
            emitPartial(finishedText, segmentID: segmentID)
        }
    }

    private func schedulePartial() {
        guard partialTask == nil, let requestID, let segmentID else { return }
        let snapshot = buffer
        guard !snapshot.isEmpty else { return }
        lastPartialSample = sampleClock
        let recognizer = self.recognizer
        let targetRate = self.targetSampleRate
        partialTask = Task { [weak self] in
            guard let self else { return }
            var text: String?
            do {
                text = try await recognizer.recognize(
                    samples: snapshot, sampleRate: targetRate,
                    requestID: requestID, segmentID: segmentID)
            } catch {
                await self.failPartial()
                return
            }
            await self.completePartial(text: text, segmentID: segmentID)
        }
    }

    private func completePartial(text: String?, segmentID: UUID) {
        partialTask = nil
        guard self.segmentID == segmentID, !finishing else { return }
        guard let text, !text.isEmpty else { return }
        emitPartial(join(finishedText, text), segmentID: segmentID)
    }

    private func failPartial() {
        partialTask = nil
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
