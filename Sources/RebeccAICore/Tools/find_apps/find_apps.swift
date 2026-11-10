// rebeccai-tool: FindApplicationsTool
public enum FindApplicationsTool: Tool {
    public static let definition = ToolDefinition(name: "find_apps", description: "Find installed applications by exact display name. Does not launch anything. Results may be incomplete if folders are unavailable.", fields: [
        ToolField(name: "name", description: "Application display name.", type: .string, minLength: 1, maxLength: 200),
    ], risk: .read, selectionGroup: .applications, routingKeywords: ["установлен", "установить"], routingOnOpening: true, ui: ToolUI(title: "Найти приложение", fieldLabels: ["name": "Название приложения"]))

    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        guard case let .string(name)? = arguments.values["name"], let port = context.applicationTargets else {
            throw DesktopLinkError.unavailable
        }
        let result = await port.findApplications(named: name)
        return .object([
            "applications": .array(result.candidates.map { candidate in
                .object(["name": .string(candidate.label), "path": .string(candidate.address),
                         "bundleId": .string(candidate.bundleIdentifier ?? "")])
            }),
            "inaccessibleDirectories": .array(result.inaccessibleDirectories.map { .string($0) }),
            "scope": .string("Поиск ограничен папками Applications; отсутствие в списке не доказывает, что приложения нет на компьютере."),
            "hint": .string("Если пользователь просит открыть приложение и поиск по прозвищу пуст, предложи вероятное официальное название через open_app_named. Если пользователь только проверяет установку, не запускай ничего.")
        ])
    }
}
