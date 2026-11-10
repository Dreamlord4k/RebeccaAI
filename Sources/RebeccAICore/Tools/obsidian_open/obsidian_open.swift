// rebeccai-tool: ObsidianOpenTool
public enum ObsidianOpenTool: Tool {
    public static let definition = ToolDefinition(name: "obsidian_open", description: "Open an existing Markdown note inside the configured Obsidian vault.",
        fields: [ToolField(name: "file", description: "Relative path to the Markdown note inside the vault.", type: .string, minLength: 1, maxLength: 1024)],
        risk: .write, selectionGroup: .obsidian, routingKeywords: ["заметк", "daily", "obsidian", ".md"], routingRequiresOpening: true, automaticApprovalSources: [.llm], authorityRule: .obsidianOpen, ui: ToolUI(title: "Открыть заметку Obsidian", fieldLabels: ["file": "Путь к заметке внутри хранилища"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(file)? = arguments.values["file"] else { throw ObsidianError.invalidFile }
        return try ObsidianAction.prepare(file: file, context: context)
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}
