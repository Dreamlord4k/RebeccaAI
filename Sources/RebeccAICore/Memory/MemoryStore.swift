import Darwin
import Foundation

/// Read-only snapshot source. Lives with the store so every compile list that
/// includes `MemoryStore.swift` also sees the conformance at the bottom.
public protocol MemorySnapshotProviding: Sendable {
    func list() async throws -> MemorySnapshot
}

/// Independent persistence only. Authorization and logging belong to the runner.
public actor MemoryStore {
    public static let maxRecords = 200
    public static let maxTextCharacters = 1000
    public static let maxFileBytes = 512 * 1024
    private let file: URL

    public init(file: URL) { self.file = file }

    public func load() throws -> MemorySnapshot {
        try locked { try read() }
    }

    @discardableResult
    public func save(kind: MemoryKind, text: String, scope: MemoryScope, source: MemorySource) throws -> MemoryRecord {
        try validate(text: text, scope: scope)
        return try locked {
            var snapshot = try read()
            let selected = kind == .address && scope == .global ? MemoryRecord.currentAddress(in: snapshot.records) : nil
            if let index = snapshot.records.firstIndex(where: { $0.kind == kind && $0.text == text && $0.scope == scope }) {
                let existing = snapshot.records[index]
                guard let selected, selected.id != existing.id else { return existing }
                guard existing.revision < Int.max else { throw MemoryStoreError.limitExceeded }
                let timestamp = Date(timeIntervalSinceReferenceDate: max(Date().timeIntervalSinceReferenceDate, selected.updatedAt.timeIntervalSinceReferenceDate.nextUp))
                let promoted = MemoryRecord(id: existing.id, kind: existing.kind, text: existing.text, scope: existing.scope,
                                            source: existing.source, createdAt: existing.createdAt, updatedAt: timestamp,
                                            revision: existing.revision + 1)
                snapshot.records[index] = promoted
                try commit(&snapshot)
                return promoted
            }
            guard snapshot.records.count < Self.maxRecords else { throw MemoryStoreError.limitExceeded }
            let now = selected.map { Date(timeIntervalSinceReferenceDate: max(Date().timeIntervalSinceReferenceDate, $0.updatedAt.timeIntervalSinceReferenceDate.nextUp)) } ?? Date()
            let record = MemoryRecord(id: UUID(), kind: kind, text: text, scope: scope, source: source,
                                      createdAt: now, updatedAt: now, revision: 1)
            snapshot.records.append(record)
            try commit(&snapshot)
            return record
        }
    }

    @discardableResult
    public func update(id: UUID, expectedRevision: Int, text: String, scope: MemoryScope) throws -> MemoryRecord {
        try validate(text: text, scope: scope)
        return try locked {
            var snapshot = try read()
            guard let index = snapshot.records.firstIndex(where: { $0.id == id }) else { throw MemoryStoreError.notFound }
            let old = snapshot.records[index]
            guard old.revision == expectedRevision else { throw MemoryStoreError.conflict }
            if old.text == text && old.scope == scope { return old }
            guard !snapshot.records.contains(where: { $0.id != id && $0.kind == old.kind && $0.text == text && $0.scope == scope }) else {
                throw MemoryStoreError.conflict
            }
            guard old.revision < Int.max else { throw MemoryStoreError.limitExceeded }
            let updated = MemoryRecord(id: old.id, kind: old.kind, text: text, scope: scope, source: old.source,
                                       createdAt: old.createdAt, updatedAt: Date(), revision: old.revision + 1)
            snapshot.records[index] = updated
            try commit(&snapshot)
            return updated
        }
    }

    public func remove(id: UUID, expectedRevision: Int) throws {
        try locked {
            var snapshot = try read()
            guard let index = snapshot.records.firstIndex(where: { $0.id == id }) else { throw MemoryStoreError.notFound }
            guard snapshot.records[index].revision == expectedRevision else { throw MemoryStoreError.conflict }
            snapshot.records.remove(at: index)
            try commit(&snapshot)
        }
    }

    public func clear(expectedRevision: Int) throws {
        try locked {
            var snapshot = try read()
            guard snapshot.revision == expectedRevision else { throw MemoryStoreError.conflict }
            guard !snapshot.records.isEmpty else { return }
            snapshot.records.removeAll()
            try commit(&snapshot)
        }
    }

    public func setEnabled(_ enabled: Bool, expectedRevision: Int) throws {
        try locked {
            var snapshot = try read()
            guard snapshot.revision == expectedRevision else { throw MemoryStoreError.conflict }
            guard snapshot.enabled != enabled else { return }
            snapshot.enabled = enabled
            try commit(&snapshot)
        }
    }

    /// Commits all legacy address preferences and the marker in one transaction.
    public func migrateAddresses(_ names: [String]) throws {
        try locked {
            var snapshot = try read()
            guard !snapshot.migrationComplete else { return }
            for name in names { try validate(text: name, scope: .global) }
            let now = Date()
            for name in names {
                guard !snapshot.records.contains(where: { $0.kind == .address && $0.scope == .global && $0.text == name }) else { continue }
                guard snapshot.records.count < Self.maxRecords else { throw MemoryStoreError.limitExceeded }
                snapshot.records.append(MemoryRecord(id: UUID(), kind: .address, text: name, scope: .global,
                                                     source: .migration, createdAt: now, updatedAt: now, revision: 1))
            }
            snapshot.migrationComplete = true
            try commit(&snapshot)
        }
    }

    private func validate(text: String, scope: MemoryScope) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= Self.maxTextCharacters else {
            throw MemoryStoreError.invalidRecord
        }
        if case let .topic(topic) = scope {
            guard !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, topic.count <= Self.maxTextCharacters else {
                throw MemoryStoreError.invalidRecord
            }
        }
    }

    private func read() throws -> MemorySnapshot {
        guard FileManager.default.fileExists(atPath: file.path) else { return MemorySnapshot() }
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard let size = attributes[.size] as? NSNumber, size.uint64Value <= Self.maxFileBytes else { throw MemoryStoreError.corrupt }
        let data = try Data(contentsOf: file)
        guard data.count <= Self.maxFileBytes else { throw MemoryStoreError.corrupt }
        struct Version: Decodable { let schemaVersion: Int }
        guard let version = try? JSONDecoder().decode(Version.self, from: data) else { throw MemoryStoreError.corrupt }
        guard version.schemaVersion == MemorySnapshot.currentVersion else { throw MemoryStoreError.unsupportedVersion(version.schemaVersion) }
        guard let snapshot = try? JSONDecoder().decode(MemorySnapshot.self, from: data),
              snapshot.revision >= 0, snapshot.records.count <= Self.maxRecords,
              Set(snapshot.records.map(\.id)).count == snapshot.records.count,
              snapshot.records.allSatisfy({ $0.revision > 0 && (try? validate(text: $0.text, scope: $0.scope)) != nil }) else {
            throw MemoryStoreError.corrupt
        }
        return snapshot
    }

    private func commit(_ snapshot: inout MemorySnapshot) throws {
        guard snapshot.revision < Int.max else { throw MemoryStoreError.limitExceeded }
        snapshot.revision += 1
        let data = try JSONEncoder().encode(snapshot)
        guard data.count <= Self.maxFileBytes else { throw MemoryStoreError.limitExceeded }
        let temporary = file.deletingLastPathComponent().appendingPathComponent(".memory-\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { _ = close(fd); _ = unlink(temporary.path) }
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                offset += count
            }
        }
        guard fsync(fd) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard rename(temporary.path, file.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    private func locked<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let lockPath = file.path + ".lock"
        let fd = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw MemoryStoreError.lockFailed }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw MemoryStoreError.lockFailed }
        defer { _ = flock(fd, LOCK_UN) }
        return try body()
    }
}

extension MemoryStore: MemorySnapshotProviding {
    public func list() async throws -> MemorySnapshot { try load() }
}
