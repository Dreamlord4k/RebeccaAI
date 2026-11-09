import Foundation

@main
struct MemoryStoreChecks {
    static func check(_ value: Bool, _ message: String) {
        guard value else { fatalError(message) }
        print("PASS: \(message)")
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("memory-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("memory.json")
        let first = MemoryStore(file: file), second = MemoryStore(file: file)
        let empty = try await first.load()
        check(empty.records.isEmpty && empty.enabled, "new store is empty and enabled")
        let saved = try await first.save(kind: .fact, text: "Люблю чай", scope: .global, source: .userRequest)
        let duplicate = try await second.save(kind: .fact, text: "Люблю чай", scope: .global, source: .userRequest)
        check(saved == duplicate, "duplicate save is idempotent across stores")
        let reopened = try await MemoryStore(file: file).load()
        check(reopened.records == [saved], "record survives reopening")
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        check(permissions?.intValue == 0o600, "memory file permissions are private")
        async let update1: Bool = attemptUpdate(first, saved, "чай с молоком")
        async let update2: Bool = attemptUpdate(second, saved, "чай с лимоном")
        let results = await [update1, update2]
        check(results.filter { $0 }.count == 1, "concurrent updates have exactly one winner")
        var current = try await first.load()
        check(current.records[0].revision == 2, "winner increments record revision")
        do {
            try await second.remove(id: saved.id, expectedRevision: saved.revision)
            fatalError("stale removal accepted")
        } catch MemoryStoreError.conflict { print("PASS: stale removal rejected") }
        do {
            try await first.clear(expectedRevision: empty.revision)
            fatalError("stale clear accepted")
        } catch MemoryStoreError.conflict { print("PASS: stale clear rejected") }
        try await first.setEnabled(false, expectedRevision: current.revision)
        current = try await second.load()
        check(!current.enabled && current.records.count == 1, "disabling preserves stored entries")
        do {
            _ = try await first.save(kind: .fact, text: String(repeating: "x", count: 1001), scope: .global, source: .userRequest)
            fatalError("oversized entry accepted")
        } catch MemoryStoreError.invalidRecord { print("PASS: oversized entry rejected") }
        let original = try Data(contentsOf: file)
        let denied = root.appendingPathComponent("denied")
        try FileManager.default.createDirectory(at: denied, withIntermediateDirectories: true)
        let deniedFile = denied.appendingPathComponent("memory.json")
        try original.write(to: deniedFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: denied.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: denied.path) }
        do {
            _ = try await MemoryStore(file: deniedFile).save(kind: .fact, text: "test", scope: .global, source: .userRequest)
            fatalError("permission failure was not reported")
        } catch { print("PASS: permission failure reported") }
        check(try Data(contentsOf: deniedFile) == original, "failed write preserves existing file")
        let corrupt = root.appendingPathComponent("corrupt.json")
        let damaged = Data("{broken".utf8)
        try damaged.write(to: corrupt)
        do {
            _ = try await MemoryStore(file: corrupt).save(kind: .fact, text: "test", scope: .global, source: .userRequest)
            fatalError("corrupt data was replaced")
        } catch MemoryStoreError.corrupt { print("PASS: corrupt file rejected") }
        check(try Data(contentsOf: corrupt) == damaged, "corrupt data remains untouched")
        let oversized = root.appendingPathComponent("oversized.json")
        let oversizedData = Data(repeating: 0x20, count: MemoryStore.maxFileBytes + 1)
        try oversizedData.write(to: oversized)
        do {
            _ = try await MemoryStore(file: oversized).load()
            fatalError("oversized file was accepted")
        } catch MemoryStoreError.corrupt { print("PASS: oversized file rejected") }
        check(try Data(contentsOf: oversized) == oversizedData, "oversized file remains untouched")
        let future = root.appendingPathComponent("future.json")
        let futureData = Data("{\"schemaVersion\":999}".utf8)
        try futureData.write(to: future)
        do {
            _ = try await MemoryStore(file: future).load()
            fatalError("future schema accepted")
        } catch MemoryStoreError.unsupportedVersion(999) { print("PASS: unsupported version rejected") }
        check(try Data(contentsOf: future) == futureData, "future file remains untouched")
        try await first.remove(id: current.records[0].id, expectedRevision: current.records[0].revision)
        let forgotten = try await MemoryStore(file: file).load()
        check(forgotten.records.isEmpty, "forgotten record stays removed after reopening")
        let service = MemoryService(store: first)
        _ = try await service.remember(text: "Чай", kind: .fact, scope: .global)
        _ = try await service.remember(text: "Чай", kind: .preference, scope: .global)
        do {
            _ = try await service.findUnique(text: "чай")
            fatalError("ambiguous match accepted")
        } catch MemoryServiceError.ambiguous { print("PASS: ambiguous record requires selection") }
        let serviceSnapshot = try await service.list()
        do {
            try await service.clear(revision: serviceSnapshot.revision, confirmed: false)
            fatalError("unconfirmed clear accepted")
        } catch MemoryServiceError.confirmationRequired { print("PASS: clear requires confirmation") }
        check(try await service.list().records.count == 2, "unconfirmed clear preserves entries")
        let bounded = MemoryStore(file: root.appendingPathComponent("bounded.json"))
        for index in 0..<200 {
            _ = try await bounded.save(kind: .fact, text: "record \(index)", scope: .global, source: .userRequest)
        }
        do {
            _ = try await bounded.save(kind: .fact, text: "one too many", scope: .global, source: .userRequest)
            fatalError("record limit exceeded")
        } catch MemoryStoreError.limitExceeded { print("PASS: record limit enforced") }
        check(try await bounded.load().records.count == 200, "limit failure preserves committed records")
        let bytesFile = root.appendingPathComponent("bytes.json")
        let bytesStore = MemoryStore(file: bytesFile)
        var byteLimitReached = false
        for index in 0..<200 {
            let previous = (try? Data(contentsOf: bytesFile))
            do {
                _ = try await bytesStore.save(kind: .fact, text: String(repeating: "🦊", count: 990) + String(index), scope: .global, source: .userRequest)
            } catch MemoryStoreError.limitExceeded {
                check(try Data(contentsOf: bytesFile) == previous, "file size rejection preserves previous content")
                byteLimitReached = true
                break
            }
        }
        check(byteLimitReached, "512 KiB file limit enforced")
    }

    static func attemptUpdate(_ store: MemoryStore, _ record: MemoryRecord, _ text: String) async -> Bool {
        do { _ = try await store.update(id: record.id, expectedRevision: record.revision, text: text, scope: .global); return true }
        catch MemoryStoreError.conflict { return false }
        catch { fatalError("unexpected error: \(error)") }
    }
}
