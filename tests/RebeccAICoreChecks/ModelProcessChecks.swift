import RebeccAICore

func modelProcessChecks() -> [(String, Bool)] {
    let cpu = ModelProcessMath.cpuPercent(deltaCPU: 1_000_000_000, deltaWall: 2, activeCPUs: 10)
    let core = ModelProcessMath.corePercent(deltaCPU: 1_000_000_000, deltaWall: 2)
    return [
        ("model process CPU uses all active cores", cpu == 5 && core == 50),
        ("model process CPU rejects zero intervals and reports idle as zero", ModelProcessMath.cpuPercent(deltaCPU: 1, deltaWall: 0, activeCPUs: 10) == nil && ModelProcessMath.corePercent(deltaCPU: 0, deltaWall: 1) == 0),
        ("model process sums keep missing readings unknown", ModelProcessMath.sum([1, 2, 3]) == 6 && ModelProcessMath.sum([1, nil, 3]) == nil && ModelProcessMath.sum([]) == nil && ModelProcessMath.sum([UInt64.max, 1]) == nil),
        ("model selection preserves author identity", OllamaClient.selected([OllamaLoadedModel(name: "author2/qwen3:8b", sizeBytes: 1, sizeVRAMBytes: 1, contextTokens: 8192)], name: "author1/qwen3:8b") == nil && OllamaClient.selected([OllamaLoadedModel(name: "qwen3:8b", sizeBytes: 1, sizeVRAMBytes: 1, contextTokens: 8192)], name: "qwen3:8b")?.name == "qwen3:8b"),
    ]
}
