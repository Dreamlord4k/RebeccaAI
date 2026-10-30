import Foundation
import RebeccAICore

func targetContractChecks() -> [(String, Bool)] {
    let website = TargetCandidate(id: "ulearn", label: "ulearn", kind: .website,
                                  source: .userAlias, address: "https://ulearn.me")
    let app = TargetCandidate(id: "telegram", label: "Telegram", kind: .application,
                              source: .applicationCatalog, address: "/Applications/Telegram.app",
                              bundleIdentifier: "example.telegram")
    let decoded = try? JSONDecoder().decode(TargetCandidate.self, from: JSONEncoder().encode(app))
    let request = UUID()
    let states: [TargetResult] = [.needsClarification(requestID: request, candidates: [website, app]),
                                  .dispatched(website), .launched(app, processID: 123),
                                  .verified(app, property: "active"),
                                  .failed(.accessDenied, detail: "Access denied")]
    return [("target candidates round-trip with source and identity", decoded == app),
            ("target contract represents clarification, dispatch, launch, verification and denial", states.count == 5 && states[4] == .failed(.accessDenied, detail: "Access denied"))]
}
