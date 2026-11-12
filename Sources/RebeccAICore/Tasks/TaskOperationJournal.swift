import Foundation

/// App-owned two-phase journal for Obsidian task mutations. The daily note is
/// still the source of truth; this file only prevents a retried tool call from
/// duplicating add/move.
public actor TaskOperationJournal {
    public enum Replay: Equatable, Sendable {
        case none
        case done
        case pending
    }

    private struct JournalRecord: Codable {
        let operationID: String
        let fingerprint: String
        let action: String
        let date: String
        let targetDate: String?
        var state: String
    }

    private struct JournalFile: Codable {
        var schemaVersion = 1
        var records: [JournalRecord] = []
    }

    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    public func begin(operationID: String, fingerprint: String, action: String,
                      date: String, targetDate: String?) throws -> Replay {
        guard !operationID.isEmpty, !fingerprint.isEmpty else { throw TaskServiceError.conflictingTask }
        var journal = try load()
        if let index = journal.records.firstIndex(where: { $0.operationID == operationID }) {
            let existing = journal.records[index]
            guard existing.fingerprint == fingerprint,
                  existing.action == action,
                  existing.date == date,
                  existing.targetDate == targetDate else {
                throw TaskServiceError.conflictingTask
            }
            return existing.state == "done" ? .done : .pending
        }
        journal.records.append(JournalRecord(operationID: operationID, fingerprint: fingerprint,
                                             action: action, date: date,
                                             targetDate: targetDate, state: "pending"))
        if journal.records.count > 256 {
            journal.records.removeFirst(journal.records.count - 256)
        }
        try save(journal)
        return .none
    }

    public func finish(operationID: String) throws {
        var journal = try load()
        if let index = journal.records.firstIndex(where: { $0.operationID == operationID }) {
            journal.records[index].state = "done"
            try save(journal)
        }
    }

    private func load() throws -> JournalFile {
        guard let data = try? Data(contentsOf: file) else { return JournalFile() }
        guard let journal = try? JSONDecoder().decode(JournalFile.self, from: data),
              journal.schemaVersion == 1 else { throw TaskServiceError.conflictingTask }
        return journal
    }

    private func save(_ journal: JournalFile) throws {
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(journal).write(to: file, options: .atomic)
    }
}
