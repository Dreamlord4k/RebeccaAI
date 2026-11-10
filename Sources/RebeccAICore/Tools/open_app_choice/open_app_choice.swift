// rebeccai-tool: OpenApplicationChoiceTool
public enum OpenApplicationChoiceTool: Tool {
    public static let definition = ToolDefinition(name: "open_app_choice", description: "Open an application selected by the user after ambiguity is presented.", fields: [
        ToolField(name: "name", description: "Application name.", type: .string, minLength: 1, maxLength: 200),
        ToolField(name: "path", description: "Exact path chosen by the user.", type: .string, minLength: 1, maxLength: 4096),
        ToolField(name: "bundleId", description: "Bundle identifier of the selected application.", type: .string, minLength: 1, maxLength: 200),
        ToolField(name: "candidateId", description: "Identity of the selected application.", type: .string, minLength: 1, maxLength: 4096),
    ], risk: .write, selectionGroup: .applications, automaticApprovalSources: [.userSelection], authorityRule: .selectedApplication, modelVisible: false)
    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(name)? = arguments.values["name"],
              case let .string(path)? = arguments.values["path"],
              case let .string(bundleID)? = arguments.values["bundleId"],
              case let .string(candidateID)? = arguments.values["candidateId"],
              let port = context.applicationTargets else { throw DesktopLinkError.unavailable }
        return PreparedToolAction(preview: "Открыть выбранное приложение:\n\(name)\n\(path)") {
            let results = await port.findApplications(named: name)
            guard results.inaccessibleDirectories.isEmpty,
                  let candidate = results.candidates.first(where: { $0.address == path && $0.bundleIdentifier == bundleID && $0.id == candidateID }) else {
                throw DesktopFileError.changed
            }
            let status = try await port.launchApplication(candidate)
            return .object(["status": .string(status.isActive ? "active" : "launched"),
                            "name": .string(candidate.label), "pid": .integer(Int(status.processID))])
        }
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { throw DesktopFileError.approvalRequired }
}
