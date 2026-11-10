// rebeccai-tool: RevealInFinderTool
public enum RevealInFinderTool: Tool {
    public static let definition = ToolDefinition(name: "reveal_in_finder", description: "Reveal an existing file or directory in Finder.",
        fields: [ToolField(name: "path", description: "Absolute path to the item.", type: .string, minLength: 1, maxLength: 4096)],
        risk: .write, selectionGroup: .files, routingKeywords: ["файл", "папк", "каталог", "текст", "заметк", "daily", "obsidian", ".md", ".txt", "finder"], routingRequiresOpening: true, automaticApprovalSources: [.llm], authorityRule: .reveal, ui: ToolUI(title: "Показать в Finder", fieldLabels: ["path": "Путь к файлу или папке"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        try DesktopFileAction.prepare(arguments: arguments, context: context, reveal: true)
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        throw DesktopFileError.approvalRequired
    }
}
