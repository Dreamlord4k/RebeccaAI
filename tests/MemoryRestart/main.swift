import Foundation

@main struct MemoryRestart {
    static func main() async throws {
        let store = MemoryStore(file: URL(fileURLWithPath: CommandLine.arguments[2]))
        switch CommandLine.arguments[1] {
        case "save":
            _ = try await store.save(kind: .fact, text: "restart fixture", scope: .global, source: .userRequest)
        case "read":
            let value = try await store.load()
            precondition(value.records.count == 1 && value.records[0].text == "restart fixture")
        case "forget":
            let value = try await store.load()
            let record = value.records[0]
            try await store.remove(id: record.id, expectedRevision: record.revision)
        case "empty":
            let value = try await store.load()
            precondition(value.records.isEmpty)
        default: fatalError("unknown mode")
        }
        print("PASS: process \(CommandLine.arguments[1])")
    }
}
