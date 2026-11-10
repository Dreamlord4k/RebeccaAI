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
        return [
            ("30 routing requests map to 30 tasks",
             routes.count == 30 && Set(routes.map(\.id)).count == 30
                && Set(routes.map(\.taskID)) == Set(tasks.map(\.id))
                && routes.allSatisfy { !$0.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
            ("math tool staging is valid but not registered",
             registry.diagnostics.isEmpty && MathTool.definition.definitionErrors().isEmpty
                && MathTool.definition.risk == .read
                && ToolRegistry.builtins.tools["math"] == nil),
        ]
    } catch {
        return [("math routing fixture loads", false)]
    }
}
