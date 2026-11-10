import Foundation

// rebeccai-tool: OpenSiteTool
public enum OpenSiteTool: Tool {
    public static let definition = ToolDefinition(name: "open_site", description: "Open a named website using a saved alias or an explicit URL. Ask the user if the name is unknown.", fields: [
        ToolField(name: "name", description: "Website name or explicit HTTP(S) URL supplied by the user.", type: .string, minLength: 1, maxLength: 2048),
    ], risk: .write, selectionGroup: .web, routingKeywords: ["ссылк", "http://", "https://", "браузер"], routingTargetNouns: ["сайт", "портал"], routingOnOpening: true, automaticApprovalSources: [.llm], authorityRule: .openSite, ui: ToolUI(title: "Открыть сайт", fieldLabels: ["name": "Название или адрес"]))

    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(input)? = arguments.values["name"] else { throw DesktopLinkError.invalidQuery }
        let name = WebsiteResolver.explicitName(input, nouns: definition.routingTargetNouns) ?? input
        if name.contains("://"), (try? DesktopLinkAction.validatedURL(name)) == nil { throw DesktopLinkError.invalidURL }
        guard case let .resolved(url) = WebsiteResolver.resolve(name, aliases: context.siteAliases) else {
            guard context.browserHistory != nil else { throw WebsiteChoiceRequired(name: name) }
            return PreparedToolAction(preview: "Выбрать адрес для: \(name)") {
                throw await WebsiteResolver.clarification(name: name, history: context.browserHistory)
            }
        }
        return try DesktopLinkAction.prepareURL(url, context: context)
    }

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        throw DesktopFileError.approvalRequired
    }
}

public struct WebsiteChoiceRequired: Error, LocalizedError, Sendable, CustomStringConvertible {
    public let name: String
    public let candidates: [TargetCandidate]
    public let historyUnavailable: Bool
    public var description: String { "WebsiteChoiceRequired" }
    public var errorDescription: String? { "Нужно выбрать адрес сайта «\(name)»." }
    public init(name: String, candidates: [TargetCandidate] = [], historyUnavailable: Bool = false) {
        self.name = name; self.candidates = candidates; self.historyUnavailable = historyUnavailable
    }
}
