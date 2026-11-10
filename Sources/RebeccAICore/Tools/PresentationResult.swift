import Foundation

/// User-facing outcome of one tool action. The chat feed renders this; the tool
/// audit keeps the exact arguments and raw result separately.
public struct PresentationResult: Equatable, Sendable {
    public enum Outcome: String, Sendable {
        case success, partial, failed, declined, needsClarification
    }

    public struct Link: Equatable, Sendable, Identifiable {
        public enum Kind: String, Sendable { case url, file }
        public let kind: Kind
        public let title: String
        public let address: String

        public init(kind: Kind, title: String, address: String) {
            self.kind = kind
            self.title = title
            self.address = address
        }

        public var id: String { kind.rawValue + ":" + address }
    }

    public let summary: String
    public let links: [Link]
    public let outcome: Outcome
    public let detail: String?

    public init(summary: String, links: [Link] = [], outcome: Outcome = .success, detail: String? = nil) {
        self.summary = summary
        self.links = links
        self.outcome = outcome
        self.detail = detail
    }
}
