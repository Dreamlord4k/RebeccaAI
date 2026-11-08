import Foundation
import RebeccAICore

actor CaptureAudit: ToolAudit {
    var arguments: [String: ToolValue] = [:]
    var result: Result<ToolValue, any Error>?
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) { self.arguments = arguments }
    func finish(id: UUID, result: Result<ToolValue, any Error>) { self.result = result }
}

struct PrivateError: Error, CustomStringConvertible { var description: String { "secret failure content" } }

@main struct MemoryAuditChecks {
    static func main() async throws {
        let capture = CaptureAudit(), audit = MemoryAudit(downstream: capture), id = UUID(), record = UUID()
        try await audit.begin(id: id, name: "memory_save", source: .llm,
                              arguments: ["text": .string("secret content"), "id": .string(record.uuidString)])
        let arguments = await capture.arguments
        precondition(arguments == ["id": .string(record.uuidString)])
        try await audit.finish(id: id, result: .success(.string("secret result")))
        guard case .success(.null)? = await capture.result else { fatalError("result leaked") }
        let next = UUID()
        try await audit.begin(id: next, name: "memory_save", source: .llm, arguments: ["id": .string("secret content")])
        let hiddenArguments = await capture.arguments
        precondition(hiddenArguments.isEmpty)
        try await audit.finish(id: next, result: .failure(PrivateError()))
        guard case let .failure(error)? = await capture.result,
              !String(describing: error).contains("secret") else { fatalError("error leaked") }
        let ordinary = UUID()
        try await audit.begin(id: ordinary, name: "other_tool", source: .ui, arguments: ["text": .string("normal")])
        let normalArguments = await capture.arguments
        precondition(normalArguments == ["text": .string("normal")])
        try await audit.finish(id: ordinary, result: .success(.string("normal result")))
        guard case .success(.string("normal result"))? = await capture.result else { fatalError("ordinary result altered") }
        print("PASS: memory audit removes content and errors; ordinary tools remain unchanged")
    }
}
