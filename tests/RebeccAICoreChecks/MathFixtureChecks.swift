import Foundation
import RebeccAICore

private struct MathRoutingFixture: Decodable {
    let id: String
    let taskID: String
    let request: String
}

private struct MathTaskIdentifier: Decodable {
    let id: String
}

private func mathFixturePath(_ name: String) -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("tests/fixtures/\(name)")
}

func mathFixtureChecks() -> [(String, Bool)] {
    do {
        let taskText = try String(contentsOf: mathFixturePath("math-tasks.jsonl"), encoding: .utf8)
        let routeText = try String(contentsOf: mathFixturePath("math-routing.jsonl"), encoding: .utf8)
        let tasks = try taskText.split(whereSeparator: { $0.isNewline }).map {
            try JSONDecoder().decode(MathTaskIdentifier.self, from: Data($0.utf8))
        }
        let routes = try routeText.split(whereSeparator: { $0.isNewline }).map {
            try JSONDecoder().decode(MathRoutingFixture.self, from: Data($0.utf8))
        }
        let registry = ToolRegistry([RegisteredTool(MathTool.self)])
        let mathSelection = ToolSelector.names(mode: .groups, registry: .builtins, context: ToolContext(),
                                               route: .action, text: "посчитай интеграл x^2", legacyPlan: [])
        let fileSelection = ToolSelector.names(mode: .groups, registry: .builtins, context: ToolContext(),
                                               route: .action, text: "прочитай файл /tmp/a.txt", legacyPlan: [])
        return [
            ("30 routing requests map to 30 tasks",
             routes.count == 30 && Set(routes.map(\.id)).count == 30
                && Set(routes.map(\.taskID)) == Set(tasks.map(\.id))
                && routes.allSatisfy { !$0.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
            ("math tool is valid and registered",
             registry.diagnostics.isEmpty && MathTool.definition.definitionErrors().isEmpty
                && MathTool.definition.risk == .read
                && ToolRegistry.builtins.tools["math"] != nil),
            ("math selection is isolated from file actions",
             mathSelection == ["math"] && !fileSelection.contains("math")),
        ]
    } catch {
        return [("math routing fixture loads", false)]
    }
}
