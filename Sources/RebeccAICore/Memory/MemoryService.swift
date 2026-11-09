import Foundation

public protocol MemorySnapshotProviding: Sendable {
    func list() async throws -> MemorySnapshot
}

public enum MemoryServiceError: Error, LocalizedError, Equatable {
    case ambiguous, confirmationRequired
    public var errorDescription: String? {
        switch self {
        case .ambiguous: "Найдено несколько записей. Уточни, какую изменить или забыть."
        case .confirmationRequired: "Для очистки памяти нужно подтверждение."
        }
    }
}

/// Shared operations; callers must establish user authorization before invoking mutations.
public struct MemoryService: Sendable, MemorySnapshotProviding {
    private let store: MemoryStore
    private let reader: any MemorySnapshotProviding

    public init(store: MemoryStore) {
        self.store = store
        self.reader = store
    }

    public init(store: MemoryStore, reader: any MemorySnapshotProviding) {
        self.store = store
        self.reader = reader
    }

    public func list() async throws -> MemorySnapshot { try await reader.list() }

    @discardableResult
    public func remember(text: String, kind: MemoryKind, scope: MemoryScope,
                         source: MemorySource = .userRequest) async throws -> MemoryRecord {
        try await store.save(kind: kind, text: text, scope: scope, source: source)
    }

    public func migrateAddresses(_ names: [String]) async throws {
        try await store.migrateAddresses(names)
    }

    public func resolvedAddress(legacyNames: [String] = [],
                                onUnavailable: (@Sendable (String) -> Void)? = nil) async throws -> String? {
        do {
            let snapshot = try await reader.list()
            guard snapshot.enabled else { return nil }
            let selected = MemoryRecord.currentAddress(in: snapshot.records)?.text
            return selected ?? (snapshot.migrationComplete ? nil : legacyNames.first)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            NSLog("RebeccAI memory address unavailable: %@", error.localizedDescription)
            onUnavailable?("Память недоступна: \(error.localizedDescription)")
            return legacyNames.first
        }
    }

    public func findUnique(text: String) async throws -> MemoryRecord {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw MemoryStoreError.notFound }
        let snapshot = try await store.load()
        let matches = snapshot.records.filter { $0.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        guard !matches.isEmpty else { throw MemoryStoreError.notFound }
        guard matches.count == 1, let record = matches.first else { throw MemoryServiceError.ambiguous }
        return record
    }

    @discardableResult
    public func update(id: UUID, revision: Int, text: String, scope: MemoryScope) async throws -> MemoryRecord {
        try await store.update(id: id, expectedRevision: revision, text: text, scope: scope)
    }

    public func forget(id: UUID, revision: Int) async throws {
        try await store.remove(id: id, expectedRevision: revision)
    }

    public func clear(revision: Int, confirmed: Bool) async throws {
        guard confirmed else { throw MemoryServiceError.confirmationRequired }
        try await store.clear(expectedRevision: revision)
    }

    public func setEnabled(_ enabled: Bool, revision: Int) async throws {
        try await store.setEnabled(enabled, expectedRevision: revision)
    }
}
