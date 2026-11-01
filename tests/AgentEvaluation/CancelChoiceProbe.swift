import Foundation
import Combine
import RebeccAICore

@MainActor final class ToolServices {
    var onPoseChange: ((CharacterPose) -> Void)?
    var logError = ""
    var dispatches: [String] = []
    func chat(text: String, history: ConversationHistory, intent: RequestIntent? = nil, onStatus: @MainActor (String) -> Void = { _ in }) async throws -> ToolLoopResult { throw ConversationError.invalidTurn }
    func recordDiagnostic(_ error: any Error) async {}
    func startSelectedWebsite(address: String, fromHistory: Bool) { dispatches.append(address) }
    func startSelectedApplication(arguments: [String: ToolValue]) {}
}
@main struct CancelChoiceProbe {
    @MainActor static func main() async {
        let services = ToolServices(), chat = ChatViewModel(services: services)
        let candidate = TargetCandidate(id: "one", label: "курс", kind: .website, source: .browserHistory, address: "https://example.com/one")
        chat.websiteChoice = WebsiteChoiceRequired(name: "курс", candidates: [candidate])
        chat.websiteAddress = candidate.address; chat.rememberWebsite = true
        var saves = 0
        chat.saveSiteAlias = { _, _ in saves += 1 }
        chat.cancelWebsite()
        await Task.yield()
        let output: ToolValue = .object(["cancelled": .boolean(chat.websiteChoice == nil), "message": .string(chat.message), "dispatches": .array(services.dispatches.map(ToolValue.string)), "saves": .integer(saves)])
        if let data = try? JSONEncoder().encode(output) { print(String(decoding: data, as: UTF8.self)) }
    }
}
