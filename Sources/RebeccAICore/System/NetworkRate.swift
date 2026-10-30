import Foundation

public struct NetworkCounters: Sendable {
    public let interface: String
    public let received: UInt64
    public let sent: UInt64
    public let time: TimeInterval
    public init(interface: String, received: UInt64, sent: UInt64, time: TimeInterval) {
        self.interface = interface; self.received = received; self.sent = sent; self.time = time
    }
}

public struct NetworkRate: Equatable, Sendable {
    public let incomingMbps: Double
    public let outgoingMbps: Double
    public static func between(_ before: NetworkCounters, _ after: NetworkCounters) -> NetworkRate? {
        let elapsed = after.time - before.time
        guard before.interface == after.interface, elapsed.isFinite, elapsed > 0,
              after.received >= before.received, after.sent >= before.sent else { return nil }
        return NetworkRate(incomingMbps: Double(after.received - before.received) * 8 / elapsed / 1_000_000,
                           outgoingMbps: Double(after.sent - before.sent) * 8 / elapsed / 1_000_000)
    }
}
