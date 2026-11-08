import Foundation

/// Runtime capabilities reported by the model server. This is intentionally
/// separate from routing: a model may support thinking and still be routed to
/// fast mode by policy.
public struct ModelCapabilities: Equatable, Sendable {
    public let model: String
    public let isKnown: Bool
    public let thinking: Bool
    public let vision: Bool
    public let audio: Bool
    public let tools: Bool
    public let contextTokens: Int?
    public let version: String?
    public let stale: Bool
    public let reason: String?

    public init(model: String, isKnown: Bool, thinking: Bool, vision: Bool, audio: Bool,
                tools: Bool, contextTokens: Int?, version: String?, stale: Bool = false,
                reason: String? = nil) {
        self.model = model
        self.isKnown = isKnown
        self.thinking = thinking
        self.vision = vision
        self.audio = audio
        self.tools = tools
        self.contextTokens = contextTokens
        self.version = version
        self.stale = stale
        self.reason = reason
    }

    public static func unknown(model: String, reason: String) -> ModelCapabilities {
        ModelCapabilities(model: model, isKnown: false, thinking: false, vision: false,
                          audio: false, tools: false, contextTokens: nil, version: nil,
                          reason: reason)
    }

    public static func from(_ info: OllamaModelInfo) -> ModelCapabilities {
        let values = info.capabilities.map { Set($0) }
        return ModelCapabilities(
            model: info.model,
            isKnown: values != nil,
            thinking: values?.contains("thinking") == true,
            vision: values?.contains("vision") == true,
            audio: values?.contains("audio") == true,
            tools: values?.contains("tools") == true,
            contextTokens: info.contextTokens,
            version: info.version
        )
    }

    public func markingStale(reason: String) -> ModelCapabilities {
        ModelCapabilities(model: model, isKnown: isKnown, thinking: thinking, vision: vision,
                          audio: audio, tools: tools, contextTokens: contextTokens,
                          version: version, stale: true, reason: reason)
    }

    /// Short user-facing status. Never contains chain-of-thought.
    public var displaySummary: String {
        guard isKnown else { return "Возможности модели неизвестны (\(reason ?? "нет данных"))" }
        var parts: [String] = []
        if thinking { parts.append("thinking") }
        if vision { parts.append("vision") }
        if audio { parts.append("audio") }
        if tools { parts.append("tools") }
        let list = parts.isEmpty ? "только текст" : parts.joined(separator: ", ")
        let context = contextTokens.map { ", контекст \($0)" } ?? ""
        let stale = stale ? "; данные устарели" : ""
        return "Модель: \(list)\(context)\(stale)"
    }
}

/// Protocol used by the capability resolver. Implemented by OllamaClient and
/// by deterministic test doubles.
public protocol ModelInfoProviding: Sendable {
    func modelInfo(name: String) async throws -> OllamaModelInfo
}

public actor ModelCapabilityResolver {
    private struct Entry {
        let capabilities: ModelCapabilities
        let expiresAt: Date
    }

    private let provider: any ModelInfoProviding
    private let ttl: TimeInterval
    private let now: @Sendable () -> Date
    private var cache: [String: Entry] = [:]

    public init(provider: any ModelInfoProviding, ttl: TimeInterval = 300,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.provider = provider
        self.ttl = ttl
        self.now = now
    }

    public func capabilities(for model: String, force: Bool = false) async -> ModelCapabilities {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .unknown(model: model, reason: "empty_model") }
        let current = now()
        if !force, let entry = cache[name], entry.expiresAt > current {
            return entry.capabilities
        }
        do {
            let info = try await provider.modelInfo(name: name)
            let capabilities = ModelCapabilities.from(info)
            cache[name] = Entry(capabilities: capabilities, expiresAt: current.addingTimeInterval(ttl))
            return capabilities
        } catch is CancellationError {
            return .unknown(model: name, reason: "cancelled")
        } catch {
            let reason = Self.reason(for: error)
            if let entry = cache[name] {
                return entry.capabilities.markingStale(reason: reason)
            }
            return .unknown(model: name, reason: reason)
        }
    }

    public func invalidate(model: String? = nil) {
        if let model {
            cache.removeValue(forKey: model.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            cache.removeAll()
        }
    }

    private static func reason(for error: any Error) -> String {
        guard let ollama = error as? OllamaError else { return "probe_failed" }
        switch ollama {
        case .unavailable: return "offline"
        case .timeout: return "timeout"
        case .modelNotFound: return "model_not_found"
        case .incompatible: return "incompatible"
        default: return "probe_failed"
        }
    }
}

/// Resolves the effective request budget without changing the user's saved
/// settings. A model-reported context limit always wins over the requested one.
public struct ModelBudget: Equatable, Sendable {
    public static let minimumPromptTokens = 2048

    public let contextTokens: Int
    public let numPredictChat: Int
    public let numPredictAction: Int
    public let maxCompletionTokens: Int
    public let clamped: Bool

    public init(contextTokens: Int, numPredictChat: Int, numPredictAction: Int,
                maxCompletionTokens: Int, clamped: Bool) {
        self.contextTokens = contextTokens
        self.numPredictChat = numPredictChat
        self.numPredictAction = numPredictAction
        self.maxCompletionTokens = maxCompletionTokens
        self.clamped = clamped
    }

    public static func resolve(settings: ModelSettings,
                               capabilities: ModelCapabilities?) -> ModelBudget {
        let requested = max(1, settings.contextTokens)
        let modelContext = capabilities?.contextTokens.flatMap { $0 > 0 ? $0 : nil }
        let context = min(requested, modelContext ?? requested)
        let maxCompletion = max(1, context - minimumPromptTokens)
        let chat = min(max(1, settings.numPredictChat), maxCompletion)
        let action = min(max(1, settings.numPredictAction), maxCompletion)
        return ModelBudget(contextTokens: context, numPredictChat: chat,
                           numPredictAction: action, maxCompletionTokens: maxCompletion,
                           clamped: context != settings.contextTokens
                               || chat != settings.numPredictChat
                               || action != settings.numPredictAction)
    }
}
