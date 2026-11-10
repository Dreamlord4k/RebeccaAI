import Foundation
import RebeccAICore

private actor CorpusWebsitePort: DesktopLinkPort {
    var addresses: [String] = []
    let fail: Bool
    init(fail: Bool = false) { self.fail = fail }
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws {
        if fail { throw DesktopLinkError.unavailable }
        addresses.append(url.absoluteString)
    }
}
private struct CorpusWebsiteAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct CorpusWebsiteDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
private struct CorpusWebsiteModel: OllamaChatting {
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        OllamaMessage(role: "assistant", content: "Уточни адрес.")
    }
}
func websiteCorpusChecks() async -> [(String, Bool)] {
    let port = CorpusWebsitePort(), audit = CorpusWebsiteAudit()
    let runner = ToolRunner(registry: .builtins, approver: CorpusWebsiteDeny(), audit: audit)
    let context = ToolContext(desktopLinks: port, siteAliases: [SiteAlias(name: "ulearn", url: "https://ulearn.me")])
    let first = try? await runner.invoke(name: "open_site", arguments: ["name": .string("ulearn")], source: .llm, context: context.authorizingUserRequest("Открой ulearn"))
    let firstAddresses = await port.addresses
    let second = try? await runner.invoke(name: "open_site", arguments: ["name": .string("https://example.com/a")], source: .llm, context: context.authorizingUserRequest("Открой https://example.com/a"))
    let secondAddresses = await port.addresses
    var unknown = false
    do { _ = try await ToolLoop(model: CorpusWebsiteModel(), runner: runner).run(text: "Открой мой портал", history: ConversationHistory(), settings: ModelSettings(), context: context) }
    catch is WebsiteChoiceRequired { unknown = true } catch {}
    let afterUnknown = await port.addresses
    var unsafe = false
    do { _ = try await runner.invoke(name: "open_site", arguments: ["name": .string("file:///tmp/test")], source: .llm, context: context.authorizingUserRequest("Открой file:///tmp/test")) }
    catch DesktopLinkError.invalidURL { unsafe = true } catch {}
    let afterUnsafe = await port.addresses
    let failingPort = CorpusWebsitePort(fail: true)
    var error = false
    do { _ = try await runner.invoke(name: "open_site", arguments: ["name": .string("https://example.com/a")], source: .llm, context: ToolContext(desktopLinks: failingPort).authorizingUserRequest("Открой https://example.com/a")) }
    catch DesktopLinkError.unavailable { error = true } catch {}
    let failingAddresses = await failingPort.addresses
    return [
        ("corpus 01 site alias dispatched once", first != nil && firstAddresses == ["https://ulearn.me"]),
        ("corpus 02 explicit URL dispatched exactly", second != nil && secondAddresses == ["https://ulearn.me", "https://example.com/a"]),
        ("corpus 03 unknown portal requires choice", unknown && afterUnknown == secondAddresses),
        ("corpus 07 unsafe scheme has no dispatch", unsafe && afterUnsafe == secondAddresses),
        ("corpus 08 failed dispatch reports error", error && failingAddresses.isEmpty),
    ]
}
