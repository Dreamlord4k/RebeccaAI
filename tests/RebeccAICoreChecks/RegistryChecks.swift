import Foundation
import RebeccAICore

private enum InvalidFixture: Tool {
    static let definition = ToolDefinition(name: "bad name", description: "", fields: [], risk: .read)
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { .null }
}

func registryChecks() async -> [(String, Bool)] {
    let registry = ToolRegistry(GeneratedToolRegistry.tools)
    guard let fixture = registry.tools["fixture"] else { return [("fixture discovered by plugin", false)] }
    let definition = fixture.definition
    let schema = definition.ollamaSchema
    let schemaJSON = try? JSONEncoder().encode(schema)
    let json = schemaJSON.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let function = json?["function"] as? [String: Any]
    let parameters = function?["parameters"] as? [String: Any]
    let properties = parameters?["properties"] as? [String: [String: Any]]
    let count = properties?["count"]
    let args = try? definition.validate(["count": .integer(3)])
    let output: ToolValue?
    if let args { output = try? await fixture.run(args, ToolContext()) } else { output = nil }
    let missing = (try? definition.validate([:])) == nil
    let outside = (try? definition.validate(["count": .integer(6)])) == nil
    let extra = (try? definition.validate(["count": .integer(3), "extra": .boolean(true)])) == nil
    let duplicate = ToolRegistry([fixture, fixture])
    let invalid = ToolRegistry([RegisteredTool(InvalidFixture.self)])
    return [
        ("fixture discovered by plugin", registry.diagnostics.isEmpty && registry.tools.count == 1),
        ("schema comes from parameter description", function?["name"] as? String == "fixture"
            && count?["type"] as? String == "integer" && count?["maximum"] as? Double == 5
            && parameters?["required"] as? [String] == ["count"]),
        ("menu uses same tool definition", registry.menuItems.first?.fields.first?.label == "Количество"
            && registry.menuItems.first?.fields.first?.type == .integer),
        ("validated argument reaches handler", output == .integer(3)),
        ("invalid arguments rejected", missing && outside && extra),
        ("duplicate tools disabled", duplicate.tools.isEmpty && !duplicate.diagnostics.isEmpty),
        ("invalid tool disabled", invalid.tools.isEmpty && !invalid.diagnostics.isEmpty),
    ]
}
