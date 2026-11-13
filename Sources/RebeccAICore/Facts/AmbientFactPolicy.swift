import Foundation

/// Runtime inputs for the fact policy. Facts never create permissions; these
/// flags only decide whether an entertainment line may be shown now.
public struct AmbientFactContext: Sendable {
    public var enabled: Bool
    public var liveliness: Int
    public var quiet: Bool
    public var busy: Bool
    public var inputActive: Bool
    public var recording: Bool
    public var reminderPending: Bool

    public init(enabled: Bool = true, liveliness: Int = 2, quiet: Bool = false,
                busy: Bool = false, inputActive: Bool = false,
                recording: Bool = false, reminderPending: Bool = false) {
        self.enabled = enabled
        self.liveliness = liveliness
        self.quiet = quiet
        self.busy = busy
        self.inputActive = inputActive
        self.recording = recording
        self.reminderPending = reminderPending
    }

    public var suppressed: Bool {
        quiet || busy || inputActive || recording || reminderPending
    }
}

/// Rare, non-accumulating schedule for ambient facts. It uses a monotonic
/// clock supplied by the caller, so tests can run days in milliseconds.
public struct AmbientFactPolicy: Sendable {
    public static let recentLimit = 20
    public static let baseIntervals: [Int: TimeInterval] = [
        1: 90 * 60,
        2: 60 * 60,
        3: 40 * 60,
        4: 25 * 60,
    ]
    public static let jitterFraction = 0.10
    public static let sleepGap: TimeInterval = 5 * 60

    private var recentIDs: [String]
    private var shownIDs: Set<String>
    private var nextDue: TimeInterval?
    private var lastTick: TimeInterval?
    private var lastLiveliness: Int?
    private var intervalCounter: UInt64 = 0
    private let intervals: [Int: TimeInterval]

    /// `intervals` is a manual-check seam (REBECCAI_FACT_SECONDS); production
    /// and tests use the fixed table above.
    public init(recentIDs: [String] = [], shownIDs: [String] = [],
                intervals: [Int: TimeInterval]? = nil) {
        self.recentIDs = Self.sanitize(recentIDs)
        self.shownIDs = Set(shownIDs.filter(AmbientFact.validID))
        self.intervals = intervals ?? Self.baseIntervals
    }

    public var recent: [String] { recentIDs }
    public var shown: Set<String> { shownIDs }
    public var nextDueAt: TimeInterval? { nextDue }

    /// Returns at most one fact and always schedules one future event. Due
    /// time that passed during sleep is discarded, not replayed.
    public mutating func advance(now: TimeInterval, context: AmbientFactContext,
                                 catalog: AmbientFactCatalog) -> AmbientFact? {
        guard now.isFinite, context.enabled, (1...4).contains(context.liveliness) else {
            if now.isFinite { lastTick = now }
            nextDue = nil
            return nil
        }
        let gapLimit = max(Self.sleepGap, interval(context.liveliness) * 2)
        if let lastTick, now >= lastTick, now - lastTick <= gapLimit {
            // Continue the current baseline.
        } else {
            reset(now: now, liveliness: context.liveliness)
            return nil
        }
        self.lastTick = now
        guard lastLiveliness == context.liveliness else {
            reset(now: now, liveliness: context.liveliness)
            return nil
        }
        guard let nextDue else {
            reset(now: now, liveliness: context.liveliness)
            return nil
        }
        guard now >= nextDue else { return nil }
        guard !context.suppressed else {
            self.nextDue = now + interval(context.liveliness)
            return nil
        }
        let seed = Self.hash("\(context.liveliness):\(intervalCounter):\(recentIDs.joined(separator: ","))")
        let excluded = Set(recentIDs).union(shownIDs)
        guard let fact = catalog.select(excluding: excluded, seed: seed) else {
            self.nextDue = now + interval(context.liveliness)
            return nil
        }
        intervalCounter &+= 1
        self.nextDue = now + jitteredInterval(liveliness: context.liveliness, seed: fact.id)
        return fact
    }

    public mutating func recordShown(_ id: String) {
        guard AmbientFact.validID(id) else { return }
        shownIDs.insert(id)
        recentIDs.removeAll { $0 == id }
        recentIDs.append(id)
        recentIDs = Array(recentIDs.suffix(Self.recentLimit))
    }

    /// Called by the OS wake adapter. It deliberately does not return facts.
    public mutating func didWake(now: TimeInterval, liveliness: Int) {
        guard now.isFinite, (1...4).contains(liveliness) else { return }
        reset(now: now, liveliness: liveliness)
    }

    public static func baseInterval(_ liveliness: Int) -> TimeInterval {
        baseIntervals[liveliness] ?? baseIntervals[2]!
    }

    public func interval(_ liveliness: Int) -> TimeInterval {
        intervals[liveliness] ?? Self.baseInterval(liveliness)
    }

    private mutating func reset(now: TimeInterval, liveliness: Int) {
        lastTick = now
        lastLiveliness = liveliness
        nextDue = now + interval(liveliness)
        intervalCounter &+= 1
    }

    private func jitteredInterval(liveliness: Int, seed: String) -> TimeInterval {
        let base = interval(liveliness)
        let bucket = Self.hash("\(liveliness):\(intervalCounter):\(seed)") % 2001
        let normalized = Double(bucket) / 1000.0 - 1.0
        return base * (1.0 + Self.jitterFraction * normalized)
    }

    private static func sanitize(_ ids: [String]) -> [String] {
        var ordered: [String] = []
        for id in ids where AmbientFact.validID(id) {
            ordered.removeAll { $0 == id }
            ordered.append(id)
        }
        return Array(ordered.suffix(recentLimit))
    }

    private static func hash(_ value: String) -> UInt64 {
        var result: UInt64 = 0xcbf29ce484222325
        for byte in value.utf8 {
            result ^= UInt64(byte)
            result = result &* 0x100000001b3
        }
        return result
    }
}
