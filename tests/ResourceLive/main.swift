import Foundation
import RebeccAICore

@main
struct ResourceLiveChecks {
    static func main() async throws {
        let client = try OllamaClient()
        let models = try await client.runningModels()
        guard !models.isEmpty else {
            print("SKIP live shared backend: no model is currently loaded")
            return
        }
        let sampler = ModelProcessSampler()
        var sample = sampler.sample(models: models, selectedName: models.first?.name)
        for _ in 0..<3 {
            try await Task.sleep(for: .milliseconds(400))
            sample = sampler.sample(models: models, selectedName: models.first?.name)
        }
        precondition(sample.label.contains("Ollama") || sample.label.contains("CPU модели"))
        precondition(sample.cpuStatus == .fresh || sample.cpuStatus == .measuring || sample.cpuStatus == .unavailable)
        precondition(sample.memoryStatus == .fresh || sample.memoryStatus == .unavailable)
        print("PASS live shared backend: \(models.count) model(s), \(sample.label), CPU \(sample.cpuPercent.map { String(format: "%.2f", $0) } ?? "n/a")%, RAM \(sample.residentBytes ?? 0) bytes; \(sample.detail)")
    }
}
