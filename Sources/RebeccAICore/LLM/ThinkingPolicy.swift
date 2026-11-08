import Foundation

public enum ThinkingOrigin: String, Equatable, Sendable {
    case uiOverride = "ui_override"
    case global = "global"
    case textRequest = "text_request"
    case automatic = "automatic"
    case capabilities = "capabilities"

    public var title: String {
        switch self {
        case .uiOverride: "выбор сообщения"
        case .global: "глобальный режим"
        case .textRequest: "просьба в тексте"
        case .automatic: "авто"
        case .capabilities: "ограничение модели"
        }
    }
}

public struct ThinkingDecision: Equatable, Sendable {
    public let enabled: Bool
    /// What the user asked for before the capability gate. `requested` can be
    /// true while `enabled` is false when the model cannot think.
    public let requested: Bool
    public let score: Int
    public let reasons: [String]
    public let origin: ThinkingOrigin

    public init(enabled: Bool, score: Int, reasons: [String],
                origin: ThinkingOrigin = .automatic, requested: Bool? = nil) {
        self.enabled = enabled
        self.requested = requested ?? enabled
        self.score = score
        self.reasons = reasons
        self.origin = origin
    }

    public var summary: String {
        "think=\(enabled ? "on" : "off") requested=\(requested ? "on" : "off") "
            + "origin=\(origin.rawValue) score=\(score) " + reasons.joined(separator: ", ")
    }
}

public enum ThinkingPolicy {
    /// Prompt-shaping profile only. Thinking support comes from
    /// ModelCapabilities, never from this name check.
    public static func isQwen35(_ model: String) -> Bool {
        let value = model.lowercased()
        return value.contains("qwen3.5") || value.contains("qwen35")
    }

    /// Single mode decision. Priority: message UI override -> global mode ->
    /// automatic local analysis. Model capability is a separate hard gate.
    public static func decide(text: String, attachments: [ChatAttachment] = [],
                              history: ConversationHistory = ConversationHistory(),
                              mode: ThinkingMode = .auto, override: ThinkingMode? = nil,
                              capabilities: ModelCapabilities? = nil) -> ThinkingDecision {
        // Attachments are data: they never add a thinking signal by themselves.
        _ = attachments
        let capability = capabilities ?? .unknown(model: "unspecified", reason: "not_provided")

        let requested: Bool
        let origin: ThinkingOrigin
        let reasons: [String]
        let score: Int

        if let override, override != .auto {
            requested = override == .always
            origin = .uiOverride
            reasons = [requested ? "ui_override_think" : "ui_override_fast"]
            score = requested ? 10 : -10
        } else if mode == .always {
            requested = true
            origin = .global
            reasons = ["global_always"]
            score = 10
        } else if mode == .never {
            requested = false
            origin = .global
            reasons = ["global_never"]
            score = -10
        } else {
            let previousUserText = history.turns.last?
                .first(where: { $0.role == "user" })?.content
            let signals = ThinkingSignals.evaluate(text: text, previousUserText: previousUserText)
            if let direct = signals.direct {
                requested = direct == .think
                origin = .textRequest
            } else {
                requested = signals.score >= 3
                origin = .automatic
            }
            reasons = signals.reasons
            score = signals.score
        }

        if !capability.isKnown {
            return ThinkingDecision(enabled: false, score: score,
                                    reasons: reasons + ["capabilities_unknown"],
                                    origin: .capabilities, requested: requested)
        }
        if !capability.thinking {
            return ThinkingDecision(enabled: false, score: score,
                                    reasons: reasons + ["model_without_thinking"],
                                    origin: .capabilities, requested: requested)
        }
        return ThinkingDecision(enabled: requested, score: score, reasons: reasons,
                                origin: origin, requested: requested)
    }
}
