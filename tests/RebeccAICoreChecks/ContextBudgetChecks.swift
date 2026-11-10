import Foundation
import RebeccAICore

func contextBudgetChecks() -> [(String, Bool)] {
    let small = try? ContextBudget(contextTokens: 2048, outputReserve: 512)
    let normal = try? ContextBudget(contextTokens: 8192, outputReserve: 512)
    let large = try? ContextBudget(contextTokens: 32768, outputReserve: 2048)
    let smallFits = small?.safetyMargin == 205 && small?.availableInput == 1331
        && small?.summaryCap == 256 && small?.compactionTrigger == 1064
        && small?.minimumRecentReserve == 332
    let normalFits = normal?.safetyMargin == 820 && normal?.availableInput == 6860
        && normal?.summaryCap == 1024 && normal?.compactionTrigger == 5488
        && normal?.minimumRecentReserve == 512
    let largeFits = large?.safetyMargin == 3277 && large?.availableInput == 27443
        && large?.summaryCap == 1024 && large?.compactionTrigger == 21954
        && large?.minimumRecentReserve == 512
    let cap = small?.summaryFits(256) == true && small?.summaryFits(257) == false
        && normal?.summaryFits(1024) == true && normal?.summaryFits(1025) == false

    let noOverflow = (try? ContextBudget(contextTokens: 2048, outputReserve: 1900)) == nil
    let invalid = (try? ContextBudget(contextTokens: 0, outputReserve: 1)) == nil
    let exactBoundary = (try? ContextBudget(contextTokens: 2048, outputReserve: 1638)) == nil
    let trigger = normal?.needsCompaction(estimatedInputTokens: 5488) == false
        && normal?.needsCompaction(estimatedInputTokens: 5489) == true

    return [
        ("context budget small context", smallFits),
        ("context budget normal context", normalFits),
        ("context budget large context", largeFits),
        ("context budget summary cap", cap),
        ("context budget rejects incompatible reserve", noOverflow),
        ("context budget rejects invalid context", invalid),
        ("context budget rejects exhausted summary reserve", exactBoundary),
        ("context budget trigger is 80 percent", trigger),
    ]
}
