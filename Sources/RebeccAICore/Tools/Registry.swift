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

    public var ollamaSchemas: [ToolValue] { ollamaSchemas(compact: false) }

    /// Compact schemas keep every tool and every parameter name/type but drop
    /// long field descriptions. This is a deterministic budget fallback, not a
    /// permission change and not a hidden shortlist.
    public func ollamaSchemas(compact: Bool) -> [ToolValue] {
        tools.values.map(\.definition).sorted { $0.name < $1.name }.map { $0.ollamaSchema(compact: compact) }
    }
}

extension ToolDefinition {
    public var ollamaSchema: ToolValue { ollamaSchema(compact: false) }

    public func ollamaSchema(compact: Bool) -> ToolValue {
        var properties: [String: ToolValue] = [:]
        for field in fields {
            var schema: [String: ToolValue] = ["type": .string(field.type.rawValue)]
            if !compact { schema["description"] = .string(field.description) }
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
