import Foundation

// rebeccai-tool: OpenNamedApplicationTool
public enum OpenNamedApplicationTool: Tool {
    public static let definition = ToolDefinition(name: "open_app_named", description: "Open an application by its exact display name if exactly one installed match exists. Multiple matches require user selection.", fields: [
        ToolField(name: "name", description: "Exact application name supplied by the user.", type: .string, minLength: 1, maxLength: 200),
    ], risk: .write, selectionGroup: .applications, routingKeywords: ["прилож", "программ", "установлен", "установить", "актив", "активн"], routingOnOpening: true, automaticApprovalSources: [.llm], authorityRule: .openApplicationNamed, ui: ToolUI(title: "Открыть приложение по имени", fieldLabels: ["name": "Название приложения"]))

    public static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        guard case let .string(name)? = arguments.values["name"], let port = context.applicationTargets else {
            throw DesktopLinkError.unavailable
        }
        return PreparedToolAction(preview: "Открыть приложение с названием: \(name)") {
            let result = await port.findApplications(named: name)
            guard result.inaccessibleDirectories.isEmpty else { throw ApplicationResolutionError.incomplete }
            guard result.candidates.count == 1 else {
                if result.candidates.isEmpty { throw DesktopLinkError.applicationNotFound }
                throw ApplicationChoiceRequired(name: name, candidates: result.candidates)
            }
            let candidate = result.candidates[0]
            let fileName = URL(fileURLWithPath: candidate.address).deletingPathExtension().lastPathComponent
            guard ApplicationCatalog.equivalent(name, candidate.label) || ApplicationCatalog.equivalent(name, fileName) else {
                throw ApplicationChoiceRequired(name: name, candidates: result.candidates)
            }
            let launched = try await port.launchApplication(candidate)
            return .object(["status": .string(launched.isActive ? "active" : "launched"),
                            "name": .string(candidate.label), "pid": .integer(Int(launched.processID))])
        }
    }
    public static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue {
        throw DesktopFileError.approvalRequired
    }
}

public enum ApplicationResolutionError: Error, LocalizedError {
    case incomplete
    public var errorDescription: String? { "Не удалось проверить все папки приложений. Проверьте доступ и повторите." }
}

public struct ApplicationChoiceRequired: Error, LocalizedError, Sendable {
    public let name: String
    public let candidates: [TargetCandidate]
    public var errorDescription: String? { "Нужно выбрать приложение «\(name)»." }
    public init(name: String, candidates: [TargetCandidate]) { self.name = name; self.candidates = candidates }
}
