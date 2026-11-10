import Foundation

// rebeccai-tool: RunShellTool
public enum RunShellTool: Tool {
    public static let definition = ToolDefinition(name: "run_shell", description: "Run a shell command after explicit approval.",
        fields: [
            ToolField(name: "command", description: "Shell command to execute.", type: .string, minLength: 1, maxLength: 2000),
            ToolField(name: "explanation", description: "Explain what the command does.", type: .string, minLength: 1, maxLength: 500),
        ], risk: .shell, selectionGroup: .shell, routingKeywords: ["shell", "терминал", "команд", "скрипт"], routingOnCommand: true, routingRequiresCommand: true, authorityRule: .shell, ui: ToolUI(title: "Выполнить команду", fieldLabels: ["command": "Команда", "explanation": "Что делает команда"]))
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(command)? = arguments.values["command"],
              case let .string(explanation)? = arguments.values["explanation"],
              !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !command.utf8.contains(0) else { throw ShellError.invalidCommand }
        guard let shell = context.shell else { throw ShellError.unavailable }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let preview = "Команда:\n\(command)\n\nЧто делает:\n\(explanation)\n\nРабочая папка: \(home)\nКоманда работает с вашими правами и может обращаться к сети."
        let readOnly = context.allowReadOnlyShell ? ShellPolicy.parse(command) : nil
        return PreparedToolAction(preview: preview) {
            let result: ShellResult
            if let readOnly { result = try await shell.runReadOnly(readOnly) }
            else { result = try await shell.run(command: command) }
            return .object(["stdout": .string(result.stdout), "stderr": .string(result.stderr),
                            "exitCode": .integer(result.exitCode), "truncated": .boolean(result.truncated)])
        }
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}
