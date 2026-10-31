import Foundation
import RebeccAICore

private enum MetadataFixture: Tool {
    static let definition = ToolDefinition(name: "metadata_fixture", description: "Fixture.", fields: [], risk: .write,
                                           routingKeywords: ["калибровка"], automaticApprovalSources: [.llm])
    static func preview(arguments: ToolArguments, context: ToolContext) throws -> String? { "Fixture" }
    static func run(arguments: ToolArguments, context: ToolContext) async throws -> ToolValue { .boolean(true) }
}
private struct MetadataDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
private struct MetadataAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
func toolMetadataChecks() async -> [(String, Bool)] {
    let registry = ToolRegistry([RegisteredTool(MetadataFixture.self)])
    let plan = ToolPlan.names(for: "сделай калибровка", registry: registry)
    let runner = ToolRunner(registry: registry, approver: MetadataDeny(), audit: MetadataAudit())
    let model = try? await runner.invoke(name: "metadata_fixture", arguments: [:], source: .llm)
    var manualDenied = false
    do { _ = try await runner.invoke(name: "metadata_fixture", arguments: [:], source: .ui) }
    catch ToolRunnerError.denied { manualDenied = true } catch {}
    let invalid = ToolDefinition(name: "bad_auto", description: "Fixture", fields: [], risk: .write, automaticApprovalSources: [.ui]).definitionErrors()
    return [
        ("new tool supplies routing and model approval metadata", plan == ["metadata_fixture"] && model == .boolean(true)),
        ("metadata preserves approval for manual invocation", manualDenied && !invalid.isEmpty),
    ]
}
