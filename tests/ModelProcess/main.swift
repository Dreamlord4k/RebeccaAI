import Foundation
import RebeccAICore

@main
struct ModelProcessChecks {
    static func main() {
        let first = ModelProcessReading(cpuNanoseconds: 1, residentBytes: 4, footprintBytes: 5)
        let second = ModelProcessReading(cpuNanoseconds: 2, residentBytes: 6, footprintBytes: 7)
        let complete = ModelProcessSampler.summedMemory([first, second])
        let incomplete = ModelProcessSampler.summedMemory([first, nil])
        precondition(complete.resident == 10 && complete.footprint == 12)
        precondition(incomplete.resident == nil && incomplete.footprint == nil)

        let sampler = ModelProcessSampler()
        let unloaded = sampler.sample(models: [], selectedName: nil)
        precondition(unloaded.cpuStatus == .notRunning && unloaded.memoryStatus == .notRunning,
                     "an empty loaded-model list must be notRunning, not zero")
        let models = [OllamaLoadedModel(name: "qwen3:8b", sizeBytes: nil, sizeVRAMBytes: nil, contextTokens: nil)]
        var last: ModelProcessSample?
        for _ in 0..<3 {
            let sample = sampler.sample(models: models, selectedName: "qwen3:8b")
            if let cpu = sample.cpuPercent { precondition(cpu.isFinite && cpu >= 0 && cpu <= 100) }
            if let rss = sample.residentBytes { precondition(rss > 0) }
            if let footprint = sample.footprintBytes { precondition(footprint > 0) }
            last = sample
            Thread.sleep(forTimeInterval: 0.4)
        }
        if let last, last.cpuPercent != nil {
            print("PASS: model process sampler read CPU \(String(format: "%.1f", last.cpuPercent!))% and RAM \(last.residentBytes ?? 0) bytes (\(last.label))")
        } else {
            print("PASS: model process sampler honestly unavailable (\(last?.detail ?? "no sample"))")
        }
    }
}
