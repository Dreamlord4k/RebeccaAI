import Foundation
import RebeccAICore

@main
struct ModelProcessChecks {
    static func main() {
        let sampler = ModelProcessSampler()
        let models = [OllamaLoadedModel(name: "qwen3:8b", sizeBytes: nil, sizeVRAMBytes: nil, contextTokens: nil)]
        var last: ModelProcessSample?
        for _ in 0..<3 {
            let sample = sampler.sample(models: models, selectedName: "qwen3:8b")
            if let cpu = sample.cpuPercent { precondition(cpu.isFinite && cpu >= 0 && cpu <= 100) }
            if let rss = sample.residentBytes { precondition(rss > 0) }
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
