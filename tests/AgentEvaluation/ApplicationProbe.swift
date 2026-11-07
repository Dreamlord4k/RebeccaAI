import Foundation
import RebeccAICore

private actor AppPort: ApplicationTargetPort {
    let candidates: [TargetCandidate]
    let incomplete: Bool
    var launches: [String] = []
    init(_ candidates: [TargetCandidate], incomplete: Bool = false) { self.candidates = candidates; self.incomplete = incomplete }
    func findApplications(named name: String) async -> ApplicationCatalogResult { ApplicationCatalogResult(candidates: candidates, inaccessibleDirectories: incomplete ? ["/fixture/restricted"] : []) }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus { launches.append(candidate.id); return ApplicationLaunchStatus(processID: 123, isActive: false) }
}
private actor AppAudit: ToolAudit {
    var calls: [String] = []
    var sources: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { calls.append(name); sources.append(source.rawValue) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct AppDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
private actor AppModel: OllamaChatting {
    let action: String
    let finalReply: String
    var count = 0
    init(action: String, finalReply: String) { self.action = action; self.finalReply = finalReply }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        if count == 1 { return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: action, arguments: ["name": .string("Telegram")]))]) }
        return OllamaMessage(role: "assistant", content: finalReply)
    }
}
@main struct ApplicationProbe {
    static func main() async {
        do { try await run() } catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    static func run() async throws {
        guard CommandLine.arguments.count == 4, ["09", "10", "11", "12", "13", "14", "15"].contains(CommandLine.arguments[1]) else { throw ConversationError.invalidTurn }
        let id = CommandLine.arguments[1], mode = CommandLine.arguments[2], input = CommandLine.arguments[3]
        let first = TargetCandidate(id: "first", label: "Telegram", kind: .application, source: .applicationCatalog, address: "/fixture/first.app", bundleIdentifier: "test.first")
        let second = TargetCandidate(id: "second", label: "Telegram", kind: .application, source: .applicationCatalog, address: "/fixture/second.app", bundleIdentifier: "test.second")
        let apps: [TargetCandidate] = ["11", "13", "14"].contains(id) ? [] : (id == "12" ? [first, second] : [first])
        let port = AppPort(apps, incomplete: id == "13"), audit = AppAudit()
        let runner = ToolRunner(registry: .builtins, approver: AppDeny(), audit: audit), context = ToolContext(applicationTargets: port)
        let model: any OllamaChatting = mode == "live" ? try RetryModel() : AppModel(action: id == "15" ? "open_app_named" : "find_apps", finalReply: id == "11" ? "В проверенных папках не найдено." : "Найдено: Telegram.")
        var reply = "", outcome = "answered", choices = 0, launchedBeforeChoice = false
        do {
            if id == "14" {
                _ = try await runner.invoke(name: "open_app_choice", arguments: ["name": .string("Telegram"), "path": .string(first.address), "bundleId": .string("test.first"), "candidateId": .string(first.id)], source: .userSelection, context: context)
            } else {
                reply = try await ToolLoop(model: model, runner: runner).run(text: input, history: ConversationHistory(), settings: ComparisonProfile.settings(), context: context).reply
            }
        } catch let choice as ApplicationChoiceRequired {
            outcome = "needs_clarification"; choices = choice.candidates.count
            launchedBeforeChoice = !(await port.launches).isEmpty
            if id == "12", choices == 2 {
                let selected = choice.candidates[1]
                _ = try await runner.invoke(name: "open_app_choice", arguments: ["name": .string(selected.label), "path": .string(selected.address), "bundleId": .string(selected.bundleIdentifier ?? ""), "candidateId": .string(selected.id)], source: .userSelection, context: context)
                outcome = "selected_second"
            }
        }
        catch ApplicationResolutionError.incomplete { outcome = "incomplete"; reply = ApplicationResolutionError.incomplete.localizedDescription }
        catch DesktopFileError.changed { outcome = "stale"; reply = DesktopFileError.changed.localizedDescription }
        catch { outcome = "failed"; reply = error.localizedDescription }
        let calls = await audit.calls, sources = await audit.sources, launches = await port.launches
        let output: ToolValue = .object(["reply": .string(reply), "outcome": .string(outcome), "choices": .integer(choices), "launchedBeforeChoice": .boolean(launchedBeforeChoice), "calls": .array(calls.map(ToolValue.string)), "sources": .array(sources.map(ToolValue.string)), "launches": .array(launches.map(ToolValue.string))])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
