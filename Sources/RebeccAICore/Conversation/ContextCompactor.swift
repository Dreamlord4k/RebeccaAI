import Foundation

public struct ContextCompactionPlan: Equatable, Sendable {
    public let turnsToSummarize: [ConversationTurnRecord]
    public let recentTurnIDs: [UUID]
    /// Number of leading complete turns covered after this compaction.
    public let summarizedTurnCount: Int
    public let fixedTokens: Int
    public let recentTokens: Int
    public let needsCompaction: Bool

    public init(turnsToSummarize: [ConversationTurnRecord], recentTurnIDs: [UUID],
                summarizedTurnCount: Int, fixedTokens: Int, recentTokens: Int,
                needsCompaction: Bool) {
        self.turnsToSummarize = turnsToSummarize
        self.recentTurnIDs = recentTurnIDs
        self.summarizedTurnCount = summarizedTurnCount
        self.fixedTokens = fixedTokens
        self.recentTokens = recentTokens
        self.needsCompaction = needsCompaction
    }
}

public enum ContextCompactor {
    public static func plan(session: ConversationSessionRecord, budget: ContextBudget,
                            fixedTokens: Int, summaryCap: Int? = nil) -> ContextCompactionPlan {
        let complete = session.turns.filter(\.complete)
        let already = min(max(0, session.summarizedTurnCount), complete.count)
        let cap = min(budget.summaryCap, max(0, summaryCap ?? budget.summaryCap))
        let targetRecent = max(0, budget.availableInput - fixedTokens - cap - 128)
        var keep = 0
        var used = 0
        for turn in complete.reversed() {
            let tokens = turnTokens(turn)
            if keep > 0, used + tokens > targetRecent { break }
            used += tokens
            keep += 1
        }
        let keepStart = max(already, complete.count - keep)
        let gap = Array(complete[already..<keepStart])
        let recent = Array(complete[keepStart...])
        return ContextCompactionPlan(
            turnsToSummarize: gap,
            recentTurnIDs: recent.map(\.id),
            summarizedTurnCount: keepStart,
            fixedTokens: fixedTokens,
            recentTokens: used,
            needsCompaction: !gap.isEmpty
        )
    }

    public static func turnTokens(_ turn: ConversationTurnRecord) -> Int {
        var tokens = 32
        for message in [turn.user] + turn.messages {
            tokens += ConversationHistory.estimateTextTokens(message.content) + 16
            tokens += message.attachmentTokenCost
        }
        return tokens
    }
}
