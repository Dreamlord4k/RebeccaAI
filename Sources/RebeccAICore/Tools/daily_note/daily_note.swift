import Foundation

// rebeccai-tool: DailyNoteTool
public enum DailyNoteTool: Tool {
    public static let definition = ToolDefinition(
        name: "daily_note",
        description: "Create today's Obsidian daily note using the local date and configured daily folder. Never overwrites an existing note. Set open=true to open it in Obsidian after creation.",
        fields: [
            ToolField(name: "text", description: "Optional note content; empty creates an empty note.", type: .string, required: false, maxLength: 65536),
            ToolField(name: "open", description: "Open the note in Obsidian after creation.", type: .boolean, required: false),
        ],
        risk: .write, selectionGroup: .obsidian,
        // ToolPlan routes daily requests explicitly; the generic keyword route
        // must not offer this write tool for unrelated notes.
        automaticApprovalSources: [.llm],
        authorityRule: .dailyNote, ui: ToolUI(title: "Создать daily-заметку", fieldLabels: ["text": "Текст", "open": "Открыть"])
    )

    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard let settings = context.obsidian else { throw ObsidianError.unconfigured }
        let relative = try DailyTarget.relativePath(settings: settings)
        let text: String
        if case let .string(value)? = arguments.values["text"] { text = value } else { text = "" }
        let open: Bool
        if case let .boolean(value)? = arguments.values["open"] { open = value } else { open = false }
        let bytes = Data(text.utf8)
        guard bytes.count <= 65_536 else { throw WriteTextError.tooLarge }
        let root: FileTarget
        do { root = try FileTarget.resolve(settings.vaultPath, allowDirectory: true) }
        catch { throw ObsidianError.unconfigured }
        guard root.isDirectory else { throw ObsidianError.unconfigured }
        let absolute = URL(fileURLWithPath: root.resolvedPath).appendingPathComponent(relative).path
        let exists = FileManager.default.fileExists(atPath: absolute)
        var preview = exists
            ? "Daily-заметка уже существует:\n\(absolute)"
            : "Создать daily-заметку:\n\(absolute)\nНовый размер: \(bytes.count) байт"
        if open { preview += "\nОткрыть в Obsidian." }
        return PreparedToolAction(preview: preview) {
            try Task.checkCancellation()
            try DailyTarget.ensureFolder(relativePath: relative, settings: settings)
            let path = try DailyTarget.absolutePath(relative: relative, settings: settings)
            var created = false
            var message: String
            var result: [String: ToolValue] = [
                "path": .string(path),
                "relativePath": .string(relative),
            ]
            if FileManager.default.fileExists(atPath: path) {
                message = "Daily-заметка уже существует и не изменена."
            } else {
                let plan = try PreparedTextWrite.prepare(path: path, text: text, overwrite: false, allowOtherText: true)
                let written = try plan.write()
                guard try Data(contentsOf: URL(fileURLWithPath: path)) == bytes else {
                    throw WriteTextError.changed
                }
                created = true
                result["bytes"] = .integer(written)
                message = "Создана daily-заметка: \(path)."
            }
            if open {
                do {
                    let action = try ObsidianAction.prepare(file: relative, context: context)
                    _ = try await action.execute()
                    result["opened"] = .boolean(true)
                    result["url"] = .string(try ObsidianAction.url(file: relative, settings: settings).absoluteString)
                } catch {
                    result["opened"] = .boolean(false)
                    message += " Открыть в Obsidian не удалось: \(error.localizedDescription)"
                }
            }
            result["created"] = .boolean(created)
            result["message"] = .string(message)
            return .object(result)
        }
    }

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        throw DesktopFileError.approvalRequired
    }
}
