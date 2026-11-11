import Foundation

public enum ToolRisk: String, Codable, Sendable { case read, write, shell }
public enum ToolWriteTarget: String, Codable, Sendable { case file, directory }
public enum ToolGroup: String, Codable, Sendable, CaseIterable {
    case files, system, applications, web, obsidian, shell, memory, math
}
public enum ToolFieldType: String, Codable, Sendable { case string, integer, number, boolean }

public enum ToolValue: Codable, Equatable, Sendable {
    case string(String), integer(Int), number(Double), boolean(Bool), null
    case object([String: ToolValue]), array([ToolValue])

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let v = try? value.decode(Bool.self) { self = .boolean(v) }
        else if let v = try? value.decode(Int.self) { self = .integer(v) }
        else if let v = try? value.decode(Double.self), v.isFinite { self = .number(v) }
        else if let v = try? value.decode(String.self) { self = .string(v) }
        else if let v = try? value.decode([String: ToolValue].self) { self = .object(v) }
        else if let v = try? value.decode([ToolValue].self) { self = .array(v) }
        else { throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unsupported JSON value") }
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .string(let v): try value.encode(v)
        case .integer(let v): try value.encode(v)
        case .number(let v): try value.encode(v)
        case .boolean(let v): try value.encode(v)
        case .null: try value.encodeNil()
        case .object(let v): try value.encode(v)
        case .array(let v): try value.encode(v)
        }
    }
}

public struct ToolField: Sendable {
    public let name: String
    public let description: String
    public let type: ToolFieldType
    public let required: Bool
    public let minimum: Double?
    public let maximum: Double?
    public let minLength: Int?
    public let maxLength: Int?
    public let allowedValues: [String]?

    public init(name: String, description: String, type: ToolFieldType, required: Bool = true,
                minimum: Double? = nil, maximum: Double? = nil, minLength: Int? = nil, maxLength: Int? = nil,
                allowedValues: [String]? = nil) {
        self.name = name; self.description = description; self.type = type; self.required = required
        self.minimum = minimum; self.maximum = maximum; self.minLength = minLength; self.maxLength = maxLength
        self.allowedValues = allowedValues
    }
}

public struct ToolUI: Sendable {
    public let title: String
    public let fieldLabels: [String: String]
    public init(title: String, fieldLabels: [String: String] = [:]) {
        self.title = title; self.fieldLabels = fieldLabels
    }
}

public struct ToolDefinition: Sendable {
    public let name: String
    public let description: String
    public let fields: [ToolField]
    public let risk: ToolRisk
    public let ui: ToolUI?
    public let routingKeywords: [String]
    public let routingTargetNouns: [String]
    public let routingOnOpening: Bool
    public let routingRequiresOpening: Bool
    public let routingOnCommand: Bool
    public let routingRequiresCommand: Bool
    public let routingOnWriting: Bool
    public let automaticApprovalSources: Set<ToolSource>
    public let requiredWriteTarget: ToolWriteTarget?
    public let authorityRule: ToolAuthorityRule
    /// Whether the model may be offered this tool. UI-only and bridge-only
    /// tools stay registered and executable through the same Runner.
    public let modelVisible: Bool
    public let selectionGroup: ToolGroup?
    public let selectionDependencies: [ToolGroup]

    public init(name: String, description: String, fields: [ToolField], risk: ToolRisk,
                selectionGroup: ToolGroup? = nil, selectionDependencies: [ToolGroup] = [],
                routingKeywords: [String] = [], routingTargetNouns: [String] = [], routingOnOpening: Bool = false, routingRequiresOpening: Bool = false,
                routingOnCommand: Bool = false, routingRequiresCommand: Bool = false, routingOnWriting: Bool = false,
                automaticApprovalSources: Set<ToolSource> = [], requiredWriteTarget: ToolWriteTarget? = nil,
                authorityRule: ToolAuthorityRule = .explicitApproval, modelVisible: Bool = true, ui: ToolUI? = nil) {
        self.name = name; self.description = description; self.fields = fields; self.risk = risk; self.ui = ui
        self.routingKeywords = routingKeywords; self.routingTargetNouns = routingTargetNouns; self.routingOnOpening = routingOnOpening
        self.routingRequiresOpening = routingRequiresOpening; self.automaticApprovalSources = automaticApprovalSources
        self.routingOnCommand = routingOnCommand; self.routingRequiresCommand = routingRequiresCommand
        self.routingOnWriting = routingOnWriting; self.requiredWriteTarget = requiredWriteTarget
        self.authorityRule = authorityRule; self.modelVisible = modelVisible
        self.selectionGroup = selectionGroup; self.selectionDependencies = selectionDependencies
    }
}

public struct ToolArguments: Sendable {
    public let values: [String: ToolValue]
    init(_ values: [String: ToolValue]) { self.values = values }
}

public struct ToolContext: Sendable {
    public let system: (any SystemPort)?
    public let files: (any FileSearchPort)?
    public let desktopFiles: (any DesktopFilePort)?
    public let desktopLinks: (any DesktopLinkPort)?
    public let siteAliases: [SiteAlias]
    public let applicationTargets: (any ApplicationTargetPort)?
    public let obsidian: ObsidianSettings?
    public let shell: (any ShellPort)?
    public let allowReadOnlyShell: Bool
    public let vaultBoundary: FileTarget?
    public let toolTimeoutSeconds: Int?
    public let browserHistory: (any BrowserHistoryPort)?
    public let resultOrigins: [ToolResultOrigin]
    public let writeScope: WriteScope?
    public let memory: MemoryService?
    public let memoryIntent: MemoryIntent?
    public let memoryExpectedRevision: Int?
    public let userAuthority: UserToolAuthority?
    public init(system: (any SystemPort)? = nil, files: (any FileSearchPort)? = nil,
                desktopFiles: (any DesktopFilePort)? = nil, desktopLinks: (any DesktopLinkPort)? = nil, siteAliases: [SiteAlias] = [], applicationTargets: (any ApplicationTargetPort)? = nil, obsidian: ObsidianSettings? = nil, shell: (any ShellPort)? = nil, allowReadOnlyShell: Bool = false, vaultBoundary: FileTarget? = nil, toolTimeoutSeconds: Int? = nil, browserHistory: (any BrowserHistoryPort)? = nil, resultOrigins: [ToolResultOrigin] = [], writeScope: WriteScope? = nil, memory: MemoryService? = nil, memoryIntent: MemoryIntent? = nil, memoryExpectedRevision: Int? = nil, userAuthority: UserToolAuthority? = nil) {
        self.system = system; self.files = files; self.desktopFiles = desktopFiles; self.desktopLinks = desktopLinks; self.siteAliases = siteAliases; self.applicationTargets = applicationTargets; self.obsidian = obsidian; self.shell = shell; self.allowReadOnlyShell = allowReadOnlyShell; self.vaultBoundary = vaultBoundary; self.toolTimeoutSeconds = toolTimeoutSeconds; self.browserHistory = browserHistory; self.resultOrigins = resultOrigins; self.writeScope = writeScope; self.memory = memory; self.memoryIntent = memoryIntent; self.memoryExpectedRevision = memoryExpectedRevision; self.userAuthority = userAuthority
    }

    public func restrictingVault(to boundary: FileTarget) -> ToolContext {
        ToolContext(system: system, files: files, desktopFiles: desktopFiles, desktopLinks: desktopLinks,
                    siteAliases: siteAliases, applicationTargets: applicationTargets, obsidian: obsidian,
                    shell: shell, allowReadOnlyShell: allowReadOnlyShell, vaultBoundary: boundary, toolTimeoutSeconds: toolTimeoutSeconds, browserHistory: browserHistory, resultOrigins: resultOrigins, writeScope: writeScope, memory: memory, memoryIntent: memoryIntent, memoryExpectedRevision: memoryExpectedRevision, userAuthority: userAuthority)
    }

    public func withResultOrigins(_ origins: [ToolResultOrigin]) -> ToolContext {
        ToolContext(system: system, files: files, desktopFiles: desktopFiles, desktopLinks: desktopLinks,
                    siteAliases: siteAliases, applicationTargets: applicationTargets, obsidian: obsidian,
                    shell: shell, allowReadOnlyShell: allowReadOnlyShell, vaultBoundary: vaultBoundary,
                    toolTimeoutSeconds: toolTimeoutSeconds, browserHistory: browserHistory, resultOrigins: origins, writeScope: writeScope, memory: memory, memoryIntent: memoryIntent, memoryExpectedRevision: memoryExpectedRevision, userAuthority: userAuthority)
    }

    public func authorizingUserRequest(_ text: String, selection: RequestIntent? = nil) -> ToolContext {
        ToolContext(system: system, files: files, desktopFiles: desktopFiles, desktopLinks: desktopLinks,
                    siteAliases: siteAliases, applicationTargets: applicationTargets, obsidian: obsidian,
                    shell: shell, allowReadOnlyShell: allowReadOnlyShell, vaultBoundary: vaultBoundary,
                    toolTimeoutSeconds: toolTimeoutSeconds, browserHistory: browserHistory, resultOrigins: resultOrigins,
                    writeScope: writeScope, memory: memory, memoryIntent: memoryIntent,
                    memoryExpectedRevision: memoryExpectedRevision,
                    userAuthority: UserToolAuthority(text: text, selection: selection))
    }

    func authorizingUserRequest(_ text: String, task: ToolTaskState,
                                reply: UserRequestContext? = nil) -> ToolContext {
        ToolContext(system: system, files: files, desktopFiles: desktopFiles, desktopLinks: desktopLinks,
                    siteAliases: siteAliases, applicationTargets: applicationTargets, obsidian: obsidian,
                    shell: shell, allowReadOnlyShell: allowReadOnlyShell, vaultBoundary: vaultBoundary,
                    toolTimeoutSeconds: toolTimeoutSeconds, browserHistory: browserHistory, resultOrigins: resultOrigins,
                    writeScope: writeScope, memory: memory, memoryIntent: memoryIntent,
                    memoryExpectedRevision: memoryExpectedRevision,
                    userAuthority: UserToolAuthority(text: text, task: task,
                                                     reply: reply ?? UserRequestContext(text: text)))
    }

    func authorizingUserRequest(_ text: String, task: ToolTaskState,
                                clarifiedPath: String, isDirectory: Bool) -> ToolContext {
        ToolContext(system: system, files: files, desktopFiles: desktopFiles, desktopLinks: desktopLinks,
                    siteAliases: siteAliases, applicationTargets: applicationTargets, obsidian: obsidian,
                    shell: shell, allowReadOnlyShell: allowReadOnlyShell, vaultBoundary: vaultBoundary,
                    toolTimeoutSeconds: toolTimeoutSeconds, browserHistory: browserHistory, resultOrigins: resultOrigins,
                    writeScope: writeScope, memory: memory, memoryIntent: memoryIntent,
                    memoryExpectedRevision: memoryExpectedRevision,
                    userAuthority: UserToolAuthority(text: text, task: task,
                                                     clarifiedPath: clarifiedPath, isDirectory: isDirectory))
    }

    func authorizingUserRequest(_ text: String, selection: RequestIntent?, referencedFile: String) -> ToolContext {
        ToolContext(system: system, files: files, desktopFiles: desktopFiles, desktopLinks: desktopLinks,
                    siteAliases: siteAliases, applicationTargets: applicationTargets, obsidian: obsidian,
                    shell: shell, allowReadOnlyShell: allowReadOnlyShell, vaultBoundary: vaultBoundary,
                    toolTimeoutSeconds: toolTimeoutSeconds, browserHistory: browserHistory, resultOrigins: resultOrigins,
                    writeScope: writeScope, memory: memory, memoryIntent: memoryIntent,
                    memoryExpectedRevision: memoryExpectedRevision,
                    userAuthority: UserToolAuthority(text: text, selection: selection, referencedFile: referencedFile))
    }

    func authorizingUserRequest(_ text: String, referencedURL: String) -> ToolContext {
        ToolContext(system: system, files: files, desktopFiles: desktopFiles, desktopLinks: desktopLinks,
                    siteAliases: siteAliases, applicationTargets: applicationTargets, obsidian: obsidian,
                    shell: shell, allowReadOnlyShell: allowReadOnlyShell, vaultBoundary: vaultBoundary,
                    toolTimeoutSeconds: toolTimeoutSeconds, browserHistory: browserHistory, resultOrigins: resultOrigins,
                    writeScope: writeScope, memory: memory, memoryIntent: memoryIntent,
                    memoryExpectedRevision: memoryExpectedRevision,
                    userAuthority: UserToolAuthority(text: text, referencedURL: referencedURL))
    }

    public func withWriteScope(_ scope: WriteScope?) -> ToolContext {
        ToolContext(system: system, files: files, desktopFiles: desktopFiles, desktopLinks: desktopLinks,
                    siteAliases: siteAliases, applicationTargets: applicationTargets, obsidian: obsidian,
                    shell: shell, allowReadOnlyShell: allowReadOnlyShell, vaultBoundary: vaultBoundary,
                    toolTimeoutSeconds: toolTimeoutSeconds, browserHistory: browserHistory, resultOrigins: resultOrigins, writeScope: scope, memory: memory, memoryIntent: memoryIntent, memoryExpectedRevision: memoryExpectedRevision, userAuthority: userAuthority)
    }
}

public protocol Tool: Sendable {
    static var definition: ToolDefinition { get }
    /// Pure argument normalization applied before type validation. Tools use it
    /// for aliases and model-friendly forms; it cannot grant authority or change
    /// the operation's effect.
    static func normalize(arguments: [String: ToolValue]) -> [String: ToolValue]
    static func preview(arguments: ToolArguments, context: ToolContext) throws -> String?
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue
    static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction
}

public extension Tool {
    static func normalize(arguments: [String: ToolValue]) -> [String: ToolValue] { arguments }
    static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { nil }
    static func prepare(arguments: ToolArguments, context: ToolContext) throws -> PreparedToolAction {
        PreparedToolAction(preview: try preview(arguments: arguments, context: context)) {
            try await run(arguments: arguments, context: context)
        }
    }
}

public struct PreparedToolAction: Sendable {
    public let preview: String?
    public let execute: @Sendable () async throws -> ToolValue
    public init(preview: String?, execute: @escaping @Sendable () async throws -> ToolValue) {
        self.preview = preview; self.execute = execute
    }
}

public struct RegisteredTool: Sendable {
    public let definition: ToolDefinition
    public let normalize: @Sendable ([String: ToolValue]) -> [String: ToolValue]
    public let preview: @Sendable (ToolArguments, ToolContext) throws -> String?
    public let run: @Sendable (ToolArguments, ToolContext) async throws -> ToolValue
    public let prepare: @Sendable (ToolArguments, ToolContext) throws -> PreparedToolAction

    public init<T: Tool>(_ type: T.Type) {
        definition = T.definition
        normalize = { T.normalize(arguments: $0) }
        prepare = { try T.prepare(arguments: $0, context: $1) }
        preview = { try T.preview(arguments: $0, context: $1) }
        run = { try await T.run(arguments: $0, context: $1) }
    }
}
