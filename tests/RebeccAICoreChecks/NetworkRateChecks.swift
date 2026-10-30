import RebeccAICore

func networkRateChecks() -> [(String, Bool)] {
    let first = NetworkCounters(interface: "en0", received: 1_000, sent: 2_000, time: 10)
    let next = NetworkCounters(interface: "en0", received: 2_001_000, sent: 502_000, time: 12)
    let rate = NetworkRate.between(first, next)
    let other = NetworkCounters(interface: "en1", received: 2_001_000, sent: 502_000, time: 12)
    let reset = NetworkCounters(interface: "en0", received: 1, sent: 2, time: 12)
    let simultaneous = NetworkCounters(interface: "en0", received: 2_001_000, sent: 502_000, time: 10)
    return [
        ("network rates convert bytes to megabits per second", rate?.incomingMbps == 8 && rate?.outgoingMbps == 2),
        ("network rates reject interface switches, resets and zero interval", NetworkRate.between(first, other) == nil && NetworkRate.between(first, reset) == nil && NetworkRate.between(first, simultaneous) == nil),
    ]
}
