import Foundation
import RebeccAICore

private struct FakeGPU: GPUProviding {
    func sample() -> GPUSample {
        GPUSample(value: nil, source: "fake", unavailableReason: "process GPU unavailable", timestamp: Date())
    }
}

@main
struct ResourceSamplerChecks {
    @MainActor
    static func main() async {
        let model = ModelProcessSample(
            cpuPercent: nil, corePercent: nil, residentBytes: nil, footprintBytes: nil,
            label: "Модель не загружена", detail: "Ollama не держит выбранную модель в памяти.",
            loadedSizeBytes: nil, loadedVRAMBytes: nil,
            cpuStatus: .notRunning, memoryStatus: .notRunning
        )
        let sampler = ResourceSampler(gpuProvider: FakeGPU(), modelSample: { model })
        sampler.setEnergySaving(true)
        sampler.start()
        try? await Task.sleep(for: .milliseconds(250))
        guard let output = sampler.output else {
            fputs("FAIL: resource sampler produced no output\n", stderr)
            exit(1)
        }
        precondition(output.appCPU.attribution == .app)
        precondition(output.appMemory.attribution == .app)
        precondition(output.systemCPU.attribution == .system)
        precondition(output.gpu.attribution == .system && output.gpu.status == .unavailable)
        precondition(output.thermal.unit == .thermalState && output.thermal.thermalLevel != nil)
        precondition(output.modelCPU.attribution == .sharedBackend && output.modelCPU.status == .notRunning)
        precondition(output.memoryPressure.attribution == .system)
        precondition(output.swap.attribution == .system)
        precondition(output.stressInput.sampledAt.isFinite)
        precondition(sampler.currentInterval == 5 || sampler.currentInterval == 15,
                     "hidden HUD must use the stress cadence")

        sampler.setHUDVisible(true)
        precondition(sampler.currentInterval == 1 || sampler.currentInterval == 3,
                     "visible HUD must use the menu cadence")
        try? await Task.sleep(for: .milliseconds(250))
        guard let second = sampler.output else {
            fputs("FAIL: resource sampler stopped producing output\n", stderr)
            exit(1)
        }
        precondition(second.appMemory.status == .fresh && (second.appMemory.value ?? 0) > 0)
        if second.appCPU.status == .fresh {
            precondition((second.appCPU.value ?? -1) >= 0 && (second.appCPU.value ?? 101) <= 100)
        } else {
            precondition(second.appCPU.status == .measuring)
        }
        sampler.stop()
        precondition(!sampler.hudVisible)
        print("PASS: single resource sampler keeps app/backend/system attribution and cadence")
    }
}
