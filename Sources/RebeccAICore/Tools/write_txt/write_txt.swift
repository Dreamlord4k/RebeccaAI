import Foundation

// rebeccai-tool: WriteTextTool
public enum WriteTextTool: Tool {
    public static let definition = ToolDefinition(name: "write_txt", description: "Write UTF-8 text to a .txt file.",
        fields: [
            ToolField(name: "path", description: "Absolute .txt file path.", type: .string, minLength: 1, maxLength: 4096),
            ToolField(name: "text", description: "Text content, up to 64 KiB UTF-8.", type: .string, maxLength: 65536),
            ToolField(name: "overwrite", description: "Allow replacing an existing regular file, default false.", type: .boolean, required: false),
            ToolField(name: "version", description: "SHA-256 version from read_text; required for model-requested replacement.", type: .string, required: false, minLength: 64, maxLength: 64),
        ], risk: .write, selectionGroup: .files, automaticApprovalSources: [.llm], requiredWriteTarget: .file, authorityRule: .legacyFileWrite, modelVisible: false, ui: ToolUI(title: "Записать текстовый файл", fieldLabels: ["path": "Путь к файлу .txt", "text": "Текст", "overwrite": "Разрешить перезапись", "version": "Версия файла"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(path)? = arguments.values["path"], case let .string(text)? = arguments.values["text"] else {
            throw WriteTextError.invalidPath
        }
        if case let .string(version)? = arguments.values["version"] {
            guard path.lowercased().hasSuffix(".txt"), arguments.values["overwrite"] == .boolean(true) else { throw WriteTextError.invalidPath }
            return try GeneralTextWriteTool.prepare(arguments: ToolArguments(["path": .string(path), "text": .string(text), "version": .string(version)]), context: context)
        }
        if let boundary = context.vaultBoundary {
            let parent = try FileTarget.resolve(URL(fileURLWithPath: path).deletingLastPathComponent().path,
                                                allowDirectory: true)
            let prefix = boundary.resolvedPath == "/" ? "/" : boundary.resolvedPath + "/"
            guard parent.resolvedPath == boundary.resolvedPath || parent.resolvedPath.hasPrefix(prefix) else {
                throw ObsidianError.outsideVault
            }
            try boundary.revalidate()
        }
        let overwrite = arguments.values["overwrite"] == .boolean(true)
        let plan = try PreparedTextWrite.prepare(path: path, text: text, overwrite: overwrite)
        return PreparedToolAction(preview: plan.preview) {
            let count = try plan.write()
            return .object(["path": .string(path), "bytes": .integer(count)])
        }
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}
