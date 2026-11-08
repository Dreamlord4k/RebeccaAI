import Foundation

public struct ThinkingDecision: Equatable, Sendable {
    public let enabled: Bool
    public let score: Int
    public let reasons: [String]
    public init(enabled: Bool, score: Int, reasons: [String]) {
        self.enabled = enabled; self.score = score; self.reasons = reasons
    }
    public var summary: String {
        "think=\(enabled ? "on" : "off") score=\(score) " + reasons.joined(separator: ", ")
    }
}

public enum ThinkingPolicy {
    private static let thinkingModels = ["qwen3", "qwen35", "gemma", "deepseek-r1", "magistral", "phi4-reasoning", "phi-4-reasoning"]

    public static func supportsThinking(model: String) -> Bool {
        let value = model.lowercased()
        return thinkingModels.contains { value.contains($0) }
    }

    public static func isQwen35(_ model: String) -> Bool {
        let value = model.lowercased()
        return value.contains("qwen3.5") || value.contains("qwen35")
    }

    public static func decide(text: String, attachments: [ChatAttachment] = [], history: ConversationHistory = ConversationHistory(),
                              mode: ThinkingMode = .auto) -> ThinkingDecision {
        let lower = text.lowercased()
        var score = 0
        var reasons: [String] = []
        if contains(lower, ["подумай", "подумать", "рассуди", "think step", "think carefully"]) {
            score += 10; reasons.append("explicit_think")
        }
        if contains(lower, ["быстро", "без размышлен", "не думай", "quick", "no thinking"]) {
            return ThinkingDecision(enabled: false, score: 0, reasons: ["explicit_fast"])
        }
        if mode == .always {
            return ThinkingDecision(enabled: true, score: score, reasons: reasons + ["mode_always"])
        }
        if mode == .never {
            return ThinkingDecision(enabled: false, score: score, reasons: reasons + ["mode_never"])
        }
        if text.range(of: #"\d\s*[+\-*/×÷]\s*\d|сколько будет|процент"#, options: .regularExpression) != nil {
            score += 3; reasons.append("math")
        }
        if contains(lower, ["почему", "зачем", "как работает", "как сделать", "объясни", "why", "how does", "explain"]) {
            score += 2; reasons.append("why_how")
        }
        if contains(lower, ["код", "ошибка", "баг", "исключен", "стек", "debug", "code", "error", "traceback"]) {
            score += 2; reasons.append("code_error")
        }
        if contains(lower, ["сравни", "сравнить", "спланируй", "план", "compare", "plan", "спланируй"]) {
            score += 3; reasons.append("compare_plan")
        }
        if text.count > 200 { score += 1; reasons.append("long") }
        if contains(lower, ["затем", "после этого", "сначала", "и потом", "then"]) { score += 1; reasons.append("multi_step") }
        if !attachments.isEmpty { score += 1; reasons.append("attachments") }
        if !history.turns.isEmpty { score += 1; reasons.append("history") }
        if score == 0 && text.count <= 40 && !text.contains("?") { score -= 4; reasons.append("short_greeting") }
        return ThinkingDecision(enabled: score >= 3, score: score, reasons: reasons)
    }

    private static func contains(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }
}
