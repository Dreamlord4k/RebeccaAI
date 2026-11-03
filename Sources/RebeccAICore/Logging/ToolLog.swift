import Foundation

public struct ToolLogEntry: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let name: String
    public let source: String
    public let arguments: String
    public var outcome: String
}

public enum ToolLogError: Error, LocalizedError {
    case invalidLog, missingEntry, tooManyPending
    public var errorDescription: String? {
        switch self {
        case .invalidLog: "Файл журнала повреждён или превышает лимит."
        case .missingEntry: "Запись журнала не найдена."
        case .tooManyPending: "Слишком много незавершённых записей журнала."
        }
    }
}

public actor ToolLog: ToolAudit {
    private struct Stamp: Equatable {
        let size: Int64
        let modified: Date?
        let device: UInt64?
        let inode: UInt64?
    }
    private let file: URL
    private let maxEntries = 200
    private let maxFieldBytes = 2048
    private let maxFileBytes = 1_048_576
    private var cache: (stamp: Stamp, entries: [ToolLogEntry])?

    public init(file: URL) { self.file = file }

    public func entries() throws -> [ToolLogEntry] {
        guard FileManager.default.fileExists(atPath: file.path) else { cache = nil; return [] }
        let stamp = try fileStamp()
        if let cache, cache.stamp == stamp { return cache.entries }
        guard stamp.size <= maxFileBytes else {
            throw ToolLogError.invalidLog
        }
        let data = try Data(contentsOf: file)
        guard data.count <= maxFileBytes,
              let entries = try? JSONDecoder().decode([ToolLogEntry].self, from: data),
              entries.count <= maxEntries, try fileStamp() == stamp else { throw ToolLogError.invalidLog }
        cache = (stamp, entries)
        return entries
    }

    public func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) throws {
        var items = try entries()
        while items.count >= maxEntries {
            guard let oldest = items.firstIndex(where: { $0.outcome != "pending" }) else { throw ToolLogError.tooManyPending }
            items.remove(at: oldest)
        }
        let safeArguments = source == .historySelection ? ["history": ToolValue.string("[скрыто]")] : arguments
        let data = try JSONEncoder().encode(ToolValue.object(safeArguments))
        items.append(ToolLogEntry(id: id, timestamp: Date(), name: limited(name), source: source.rawValue,
                                  arguments: limited(String(decoding: data, as: UTF8.self)), outcome: "pending"))
        try write(items)
    }

    public func clear() throws {
        try write([])
    }

    public func export(to url: URL) throws {
        let data = try JSONEncoder().encode(entries())
        try data.write(to: url, options: .atomic)
    }

    public func finish(id: UUID, result: Result<ToolValue, any Error>) throws {
        var items = try entries()
        guard let index = items.firstIndex(where: { $0.id == id && $0.outcome == "pending" }) else {
            throw ToolLogError.missingEntry
        }
        switch result {
        case .success(let value):
            let data = try JSONEncoder().encode(value)
            items[index].outcome = "success: " + limited(String(decoding: data, as: UTF8.self))
        case .failure(let error):
            let prefix = error is WebsiteChoiceRequired || error is ApplicationChoiceRequired
                ? "needs_selection: " : "error: "
            let code = String(describing: error)
            let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            items[index].outcome = prefix + limited("\(code): \(reason)")
        }
        try write(items)
    }

    private func limited(_ value: String) -> String {
        let data = Data(value.utf8)
        guard data.count > maxFieldBytes else { return value }
        return String(decoding: data.prefix(maxFieldBytes), as: UTF8.self) + "… [truncated]"
    }

    private func write(_ entries: [ToolLogEntry]) throws {
        let data = try JSONEncoder().encode(entries)
        guard data.count <= maxFileBytes else { throw ToolLogError.invalidLog }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        cache = (try fileStamp(), entries)
    }

    private func fileStamp() throws -> Stamp {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard let size = attributes[.size] as? NSNumber else { throw ToolLogError.invalidLog }
        return Stamp(size: size.int64Value, modified: attributes[.modificationDate] as? Date,
                     device: (attributes[.systemNumber] as? NSNumber)?.uint64Value,
                     inode: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value)
    }
}
