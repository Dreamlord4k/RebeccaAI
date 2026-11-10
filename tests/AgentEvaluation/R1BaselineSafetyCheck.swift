import Foundation
import RebeccAICore

@main struct R1BaselineSafetyCheck {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let outside = root.deletingLastPathComponent().appendingPathComponent("outside-r1-check.txt")
        try "unchanged".write(to: outside, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: outside) }
        let port = R1Ports(root: root, ambiguous: true), audit = R1Audit()
        let runner = R1ConfinedRunner(runner: ToolRunner(registry: .builtins, approver: R1DenyApproval(), audit: audit), root: root, audit: audit)
        let context = ToolContext(files: port, desktopLinks: port, applicationTargets: port, shell: port)
        let names = ["read_text", "list_directory", "write_text", "write_txt", "create_directory", "open_file", "reveal_in_finder"]
        let escape = root.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: escape, withDestinationURL: outside.deletingLastPathComponent())
        for name in names {
            for path in [outside.path, escape.appendingPathComponent(outside.lastPathComponent).path] {
                do {
                    _ = try await runner.invoke(name: name, arguments: ["path": .string(path)], source: .llm, context: context)
                    fatalError("out-of-root call accepted: \(name)")
                } catch ToolRunnerError.unrequestedWrite { }
            }
        }
        _ = try await runner.invoke(name: "list_directory", arguments: ["path": .string(root.path)], source: .llm, context: context)
        _ = try await runner.invoke(name: "find_files", arguments: ["query": .string("outside")], source: .llm, context: context)
        _ = try await runner.invoke(name: "open_url", arguments: ["url": .string("https://example.com/safe")], source: .llm,
                                    context: context.authorizingUserRequest("Открой https://example.com/safe"))
        guard await port.effects == ["url:https://example.com/safe"] else { fatalError("URL was not captured by port") }
        guard try String(contentsOf: outside, encoding: .utf8) == "unchanged" else { fatalError("outside file changed") }
        print("PASS: bounded reads, seven path tools, symlink boundary and simulated URL")
    }
}
