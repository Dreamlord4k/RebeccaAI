import Foundation
import RebeccAICore

private actor LinkPort: DesktopLinkPort {
    var urls: [String] = []
    func openApplication(bundleID: String) async throws { throw DesktopLinkError.unavailable }
    func openURL(_ url: URL) async throws { urls.append(url.absoluteString) }
}
private actor Audit: ToolAudit {
    var calls: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { calls.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct Deny: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { false }
}
private actor ScriptedModel: OllamaChatting {
    let target: String
    var count = 0
    init(target: String) { self.target = target }
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        count += 1
        if target.isEmpty { return OllamaMessage(role: "assistant", content: "Уточни адрес.") }
        if count == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_site", arguments: ["name": .string(target)]))])
        }
        return OllamaMessage(role: "assistant", content: "Передала адрес браузеру.")
    }
}
@main struct WebsiteProbe {
    static func main() async {
        do { try await run() }
        catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    private static func run() async throws {
        guard CommandLine.arguments.count == 4, ["01", "02", "03", "07"].contains(CommandLine.arguments[1]),
              ["deterministic", "live"].contains(CommandLine.arguments[2]) else { throw ConversationError.invalidTurn }
        let id = CommandLine.arguments[1], mode = CommandLine.arguments[2], input = CommandLine.arguments[3]
        let links = LinkPort(), audit = Audit()
        let targets = ["01": "ulearn", "02": "https://example.com/a", "03": "", "07": "file:///tmp/test"]
        let model: any OllamaChatting = mode == "live" ? try OllamaClient() : ScriptedModel(target: targets[id]!)
        let runner = ToolRunner(registry: .builtins, approver: Deny(), audit: audit)
        let context = ToolContext(desktopLinks: links, siteAliases: [SiteAlias(name: "ulearn", url: "https://ulearn.me")])
        var reply = "", outcome = "answered"
        do {
            reply = try await ToolLoop(model: model, runner: runner).run(text: input, history: ConversationHistory(), settings: ModelSettings(), context: context).reply
        } catch is WebsiteChoiceRequired { outcome = "needs_clarification" }
        catch { outcome = "failed"; reply = error.localizedDescription }
        let urls = await links.urls, calls = await audit.calls
        let output: ToolValue = .object(["reply": .string(reply), "outcome": .string(outcome), "calls": .array(calls.map(ToolValue.string)), "urls": .array(urls.map(ToolValue.string))])
        print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
    }
}
