// rebeccai-tool: OpenURLTool
public enum OpenURLTool: Tool {
    public static let definition = ToolDefinition(name: "open_url", description: "Open an HTTP or HTTPS URL in the default browser.",
        fields: [ToolField(name: "url", description: "HTTP or HTTPS URL without credentials.", type: .string, minLength: 1, maxLength: 2048)],
        risk: .write, selectionGroup: .web, automaticApprovalSources: [.llm, .userSelection, .historySelection], authorityRule: .openURL, ui: ToolUI(title: "Открыть ссылку", fieldLabels: ["url": "Адрес сайта"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(value)? = arguments.values["url"] else { throw DesktopLinkError.invalidURL }
        return try DesktopLinkAction.prepareURL(DesktopLinkAction.validatedURL(value), context: context)
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}
