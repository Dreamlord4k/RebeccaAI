// rebeccai-tool: OpenFileTool
public enum OpenFileTool: Tool {
    public static let definition = ToolDefinition(name: "open_file", description: "Open an existing document of a known safe type. Scripts, executables and unknown types are refused.",
        fields: [ToolField(name: "path", description: "Absolute path to the file.", type: .string, minLength: 1, maxLength: 4096)],
        risk: .write, selectionGroup: .files, routingKeywords: ["файл", "папк", "каталог", "текст", "заметк", "daily", "obsidian", ".md", ".txt"], routingRequiresOpening: true, automaticApprovalSources: [.llm], authorityRule: .openFile, ui: ToolUI(title: "Открыть файл", fieldLabels: ["path": "Путь к файлу"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        try DesktopFileAction.prepare(arguments: arguments, context: context, reveal: false)
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        throw DesktopFileError.approvalRequired
    }
}
