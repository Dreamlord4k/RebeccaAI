import Foundation

enum HUDOllamaStatus: Equatable {
    case checking, loaded, unloaded, offline, unknown
}

struct HUDSample {
    let time: TimeInterval
    let cpu: Double?
    let memory: Double?
    let disk: Double?
}

struct HUDHistory {
    private(set) var samples: [HUDSample] = []

    mutating func append(_ sample: HUDSample) {
        guard sample.time.isFinite else { return }
        if let previous = samples.last, sample.time < previous.time { samples.removeAll() }
        samples.append(sample)
        samples.removeAll { sample.time - $0.time > 60 }
    }

    mutating func reset() { samples.removeAll() }
}
