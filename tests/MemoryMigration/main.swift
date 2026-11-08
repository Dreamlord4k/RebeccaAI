import Foundation

@main struct MemoryMigrationChecks {
    static func main() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("memory-migration-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MemoryStore(file: root.appendingPathComponent("memory.json"))
        let service = MemoryService(store: store)
        try await service.migrateAddresses(["Сэм", "Солнышко", "Сэм"])
        let first = try await service.list()
        precondition(first.migrationComplete && first.records.count == 2 && first.records.allSatisfy { $0.kind == .address && $0.source == .migration })
        let address = try await service.resolvedAddress()
        precondition(address != nil)
        let deleted = first.records.first!
        try await service.forget(id: deleted.id, revision: deleted.revision)
        try await service.migrateAddresses(["Сэм", "Солнышко"])
        let repeated = try await MemoryStore(file: root.appendingPathComponent("memory.json")).load()
        precondition(repeated.records.count == 1 && !repeated.records.contains { $0.id == deleted.id || $0.text == deleted.text })
        try await service.setEnabled(false, revision: repeated.revision)
        let disabled = try await service.resolvedAddress()
        precondition(disabled == nil)
        let badStore = MemoryStore(file: root.appendingPathComponent("bad.json"))
        do {
            try await badStore.migrateAddresses(["valid", String(repeating: "x", count: 1001)])
            fatalError("invalid migration accepted")
        } catch MemoryStoreError.invalidRecord {}
        let bad = try await badStore.load()
        precondition(!bad.migrationComplete && bad.records.isEmpty)
        print("PASS: atomic migration, repeat after forget, resolver off and invalid migration")
    }
}
