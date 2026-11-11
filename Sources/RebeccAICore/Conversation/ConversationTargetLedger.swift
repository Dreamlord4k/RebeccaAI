import Foundation

/// Only a successful Runner invocation may add an entry. Assistant prose and
/// model tool-call proposals never become targets.
public struct ConversationTargetLedger: Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable { case created, written, read, opened }
    public struct Entry: Codable, Equatable, Sendable {
        public let path: String
        public let role: Role
        public let turnID: UUID
        public let confirmedAt: Date
    }

    public private(set) var files: [Entry] = []
    public init() {}

    public mutating func record(tool: String, arguments: [String: ToolValue], result: ToolValue,
                                turnID: UUID, at: Date = Date()) {
        if case let .object(fields) = result, fields["error"] == .boolean(true) { return }
        // The Runner result is authoritative: a vault-relative argument may be
        // resolved to an absolute path, and daily_note has no path argument.
        let resultPath: String? = {
            guard case let .object(fields) = result, case let .string(value)? = fields["path"],
                  value.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: value).standardizedFileURL.path
        }()
        let argumentPath: String? = {
            guard case let .string(value)? = arguments["path"], value.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: value).standardizedFileURL.path
        }()
        guard let path = resultPath ?? argumentPath else { return }
        let role: Role
        switch tool {
        case "write_text", "write_txt":
            role = arguments["version"] == nil ? .created : .written
        case "daily_note":
            if case let .object(fields) = result, fields["created"] == .boolean(true) {
                role = .created
            } else {
                role = .written
            }
        case "read_text": role = .read
        case "open_file", "reveal_in_finder": role = .opened
        default: return
        }
        files.append(Entry(path: path, role: role, turnID: turnID, confirmedAt: at))
        if files.count > 128 { files.removeFirst(files.count - 128) }
    }

    public enum Resolution: Equatable, Sendable { case none, path(String), ambiguous([String]) }

    public func resolve(_ text: String) -> Resolution {
        let visible = ToolAuthorization.maskQuotes(text)
        if WriteScope.mentionedPaths(in: visible).count > 0 { return .none }
        let lower = visible.lowercased()
        guard lower.range(of: #"(?i)\b(?:тот|этот|указанный|последний|наш)\s+(?:файл|документ)|\b(?:та|эта)\s+заметка|\b(?:туда|в\s+него|в\s+не[её]|его|е[её])\b"#,
                          options: .regularExpression) != nil else { return .none }
        let writing = CommandVerb.containsWriting(visible)
        let reading = CommandVerb.startsReading(visible)
        let preferred: Set<Role> = writing ? [.created, .written] : reading ? [.read] : [.opened, .created, .written, .read]
        let unique = Array(Set(files.filter { preferred.contains($0.role) }.map(\.path))).sorted()
        if unique.count == 1 { return .path(unique[0]) }
        if unique.count > 1 {
            if lower.contains("последний"), let last = files.last(where: { preferred.contains($0.role) }) {
                return .path(last.path)
            }
            return .ambiguous(unique)
        }
        return .none
    }
}
