import Foundation
import RebeccAICore

private actor LinkProbe: DesktopLinkPort {
    var calls: [String] = []
    func openApplication(bundleID: String) async throws { calls.append(bundleID) }
    func openURL(_ url: URL) async throws { calls.append(url.absoluteString) }
}
private struct LinkAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct LinkApprover: ToolApprover {
    let answer: Bool
    var expected: String? = nil
    func approve(_ request: ApprovalRequest) async throws -> Bool {
        if let expected, !request.preview.contains(expected) { throw DesktopLinkError.invalidURL }
        return answer
    }
}

func desktopLinkChecks() async -> [(String, Bool)] {
    let unsafe = ["file:///tmp/a", "javascript:alert(1)", "https://user@example.com", "https://user:pass@example.com", "https:///missing", "https://example.com/with space"]
    let rejectsUnsafe = unsafe.allSatisfy { (try? DesktopLinkAction.validatedURL($0)) == nil }
    let accepts = (try? DesktopLinkAction.validatedURL("https://example.com/a?b=1"))?.absoluteString == "https://example.com/a?b=1"
    let youtube = try? DesktopLinkAction.youtubeURL("кот & dog/猫")
    let exact = youtube?.absoluteString == "https://www.youtube.com/results?search_query=%D0%BA%D0%BE%D1%82%20%26%20dog%2F%E7%8C%AB"
    let probe = LinkProbe()
    let context = ToolContext(desktopLinks: probe)
    let reject = ToolRunner(registry: .builtins, approver: LinkApprover(answer: false), audit: LinkAudit())
    var denied = false
    do { _ = try await reject.invoke(name: "youtube_search", arguments: ["query": .string("кот & dog/猫")], source: .ui, context: context) }
    catch ToolRunnerError.denied { denied = true } catch {}
    let noneAfterDeny = await probe.calls.isEmpty
    let accept = ToolRunner(registry: .builtins, approver: LinkApprover(answer: true, expected: youtube?.absoluteString), audit: LinkAudit())
    let result = try? await accept.invoke(name: "youtube_search", arguments: ["query": .string("кот & dog/猫")], source: .ui, context: context)
    let calls = await probe.calls
    var invalidID = false
    do { _ = try await accept.invoke(name: "open_app", arguments: ["bundleId": .string("com.test;echo")], source: .ui, context: context) }
    catch DesktopLinkError.invalidBundleID { invalidID = true } catch {}
    return [
        ("unsafe URLs rejected", rejectsUnsafe && accepts),
        ("YouTube query encoded exactly", exact),
        ("denied link has no desktop action", denied && noneAfterDeny),
        ("approved YouTube search uses displayed URL", result == .object(["status": .string("dispatched")]) && calls == [youtube?.absoluteString ?? ""]),
        ("invalid application identifier rejected", invalidID),
    ]
}
