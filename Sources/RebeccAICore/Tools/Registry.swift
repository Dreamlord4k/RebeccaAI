import Foundation

public struct ToolRegistry: Sendable {
    public let tools: [String: RegisteredTool]
    public let diagnostics: [String]

    public init(_ candidates: [RegisteredTool]) {
        let counts = Dictionary(candidates.map { ($0.definition.name, 1) }, uniquingKeysWith: +)
        var accepted: [String: RegisteredTool] = [:]
        var issues: [String] = []
        for tool in candidates {
            let definition = tool.definition
            let errors = definition.definitionErrors()
            if counts[definition.name, default: 0] > 1 {
                issues.append("Duplicate tool: \(definition.name)")
            } else if !errors.isEmpty {
                issues.append("Invalid tool \(definition.name): \(errors.joined(separator: ", "))")
            } else {
                accepted[definition.name] = tool
            }
        }
        tools = accepted
        diagnostics = issues
    }

    public static var builtins: ToolRegistry { ToolRegistry(GeneratedToolRegistry.tools) }

    public var menuItems: [ToolFormDescriptor] {
        tools.values.map(\.definition).sorted { $0.name < $1.name }.compactMap { definition in
            guard let ui = definition.ui else { return nil }
            return ToolFormDescriptor(name: definition.name, title: ui.title, fields: definition.fields.map {
                ToolFormField(name: $0.name, label: ui.fieldLabels[$0.name] ?? $0.name,
                              type: $0.type, required: $0.required)
            })
        }
    }

    public var ollamaSchemas: [ToolValue] {
        tools.values.map(\.definition).sorted { $0.name < $1.name }.map(\.ollamaSchema)
    }
}

public struct ToolFormDescriptor: Sendable {
    public let name: String
    public let title: String
    public let fields: [ToolFormField]
}

public struct ToolFormField: Sendable {
    public let name: String
    public let label: String
    public let type: ToolFieldType
    public let required: Bool
}

extension ToolDefinition {
    public var ollamaSchema: ToolValue {
        var properties: [String: ToolValue] = [:]
        for field in fields {
            var schema: [String: ToolValue] = ["type": .string(field.type.rawValue), "description": .string(field.description)]
            if let value = field.minimum { schema["minimum"] = .number(value) }
            if let value = field.maximum { schema["maximum"] = .number(value) }
            if let value = field.minLength { schema["minLength"] = .integer(value) }
            if let value = field.maxLength { schema["maxLength"] = .integer(value) }
            if let values = field.allowedValues { schema["enum"] = .array(values.map { .string($0) }) }
            properties[field.name] = .object(schema)
        }
        return .object([
            "type": .string("function"),
            "function": .object([
                "name": .string(name), "description": .string(description),
                "parameters": .object([
                    "type": .string("object"), "properties": .object(properties),
                    "required": .array(fields.filter(\.required).map { .string($0.name) }),
                    "additionalProperties": .boolean(false),
                ]),
            ]),
        ])
    }
}
