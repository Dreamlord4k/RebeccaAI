// rebeccai-tool: OpenAppTool
public enum OpenAppTool: Tool {
    public static let definition = ToolDefinition(name: "open_app", description: "Open an installed application by bundle identifier.",
        fields: [ToolField(name: "bundleId", description: "Application bundle identifier.", type: .string, minLength: 1, maxLength: 200)],
        risk: .write, selectionGroup: .applications, automaticApprovalSources: [.llm], authorityRule: .openApplication, ui: ToolUI(title: "Открыть приложение", fieldLabels: ["bundleId": "Идентификатор приложения"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(value)? = arguments.values["bundleId"] else { throw DesktopLinkError.invalidBundleID }
        return try DesktopLinkAction.prepareApp(value, context: context)
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}
