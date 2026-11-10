// rebeccai-tool: YouTubeSearchTool
public enum YouTubeSearchTool: Tool {
    public static let definition = ToolDefinition(name: "youtube_search", description: "Search YouTube for a text query in the browser.",
        fields: [ToolField(name: "query", description: "Search query.", type: .string, minLength: 1, maxLength: 200)],
        risk: .write, selectionGroup: .web, routingKeywords: ["youtube", "ютуб"], automaticApprovalSources: [.llm], authorityRule: .youtubeSearch, ui: ToolUI(title: "Поиск на YouTube", fieldLabels: ["query": "Поисковый запрос"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(value)? = arguments.values["query"] else { throw DesktopLinkError.invalidQuery }
        return try DesktopLinkAction.prepareURL(DesktopLinkAction.youtubeURL(value), context: context)
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}
