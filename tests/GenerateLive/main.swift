import Foundation
import RebeccAICore

@main
struct GenerateLiveChecks {
    static func main() async throws {
        let client = try OllamaClient()
        let model = "gemma4:e4b"
        let models = try await client.runningModels()
        guard models.contains(where: { $0.name == model }) else {
            print("SKIP live generate/unload: \(model) is not loaded")
            return
        }
        let sampler = ModelProcessSampler()
        _ = sampler.sample(models: models, selectedName: model)
        try await Task.sleep(for: .milliseconds(500))

        var settings = ModelSettings()
        settings.name = model
        settings.numPredict = 16
        settings.requestTimeoutSeconds = 120
        let generation = Task {
            try await client.chat(messages: [OllamaMessage(role: "user", content: "Ответь одним словом: да")],
                                   settings: settings)
        }
        var maxCPU: Double = 0
        var maxRAM: UInt64 = 0
        var generationSample = sampler.sample(models: models, selectedName: model)
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(300))
            generationSample = sampler.sample(models: models, selectedName: model)
            if let cpu = generationSample.cpuPercent { maxCPU = max(maxCPU, cpu) }
            if let ram = generationSample.residentBytes { maxRAM = max(maxRAM, ram) }
        }
        _ = try await generation.value

        try await client.unload(model: model)
        var unload = sampler.sample(models: [], selectedName: nil)
        for _ in 0..<30 {
            if unload.cpuStatus == .notRunning { break }
            try await Task.sleep(for: .milliseconds(300))
            unload = sampler.sample(models: [], selectedName: nil)
        }
        precondition(unload.cpuStatus == .notRunning || unload.cpuStatus == .unavailable,
                     "after unload the runner must not be reported as active")
        print("PASS live generate/unload: max model CPU \(String(format: "%.2f", maxCPU))%, max RAM \(maxRAM) bytes, unload status \(unload.cpuStatus.rawValue)")
    }
}
