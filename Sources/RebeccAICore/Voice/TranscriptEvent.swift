import Foundation

/// One recognition hypothesis. `revision` replaces the segment, never appends.
public struct TranscriptEvent: Sendable, Equatable {
    public let requestID: UUID
    public let segmentID: UUID
    public let revision: UInt64
    public let isFinal: Bool
    public let text: String
    public let startTime: TimeInterval
    public let endTime: TimeInterval

    public init(requestID: UUID, segmentID: UUID, revision: UInt64,
                isFinal: Bool, text: String,
                startTime: TimeInterval, endTime: TimeInterval) {
        self.requestID = requestID
        self.segmentID = segmentID
        self.revision = revision
        self.isFinal = isFinal
        self.text = text
        self.startTime = startTime
        self.endTime = endTime
    }
}

/// Captured PCM handed to the recognition worker. Core never logs or persists it.
public struct AudioFrame: Sendable, Equatable {
    public let samples: [Int16]
    public let sampleRate: Int
    public let timestamp: TimeInterval

    public init(samples: [Int16], sampleRate: Int, timestamp: TimeInterval) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.timestamp = timestamp
    }
}
