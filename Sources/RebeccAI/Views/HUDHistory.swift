import Foundation

enum HUDOllamaStatus: Equatable {
    case checking, loaded, unloaded, offline, unknown
}

struct HUDSample {
    let time: TimeInterval
    let cpu: Double?
    let memory: Double?
    let disk: Double?
    let appCPU: Double?
    let appMemory: Double?
    let gpu: Double?

    init(time: TimeInterval, cpu: Double?, memory: Double?, disk: Double?,
         appCPU: Double? = nil, appMemory: Double? = nil, gpu: Double? = nil) {
        self.time = time
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.appCPU = appCPU
        self.appMemory = appMemory
        self.gpu = gpu
    }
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
