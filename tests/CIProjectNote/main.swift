import Darwin
import Foundation
import RebeccAICore

private actor RejectApproval: ToolApprover {
    private(set) var requests = 0

    func approve(_ request: ApprovalRequest) async throws -> Bool {
        requests += 1
        return false
    }
}

@main
struct CIProjectNote {
    static func main() async {
        do {
            try await run()
        } catch {
            fputs("FAIL: CI project note: \(error)\n", stderr)
            exit(1)
        }
    }

    private static func run() async throws {
        guard CommandLine.arguments.count == 3 else {
            throw NSError(domain: "CIProjectNote", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "expected output directory and commit SHA"])
        }
        let build = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build").standardizedFileURL
        let output = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
        guard output.path.hasPrefix(build.path + "/") else {
            throw NSError(domain: "CIProjectNote", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "output must be inside .build"])
        }
        let commit = CommandLine.arguments[2]
        guard commit.count == 40, commit.allSatisfy({ $0.isHexDigit }) else {
            throw NSError(domain: "CIProjectNote", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "invalid commit SHA"])
        }

        let vault = output.appendingPathComponent("vault", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        let note = vault.appendingPathComponent("CI-Note.md")
        let content = """
        # RebeccaAI Project CI

        Эта заметка создана в GitHub Actions через рабочий ToolRunner и инструмент write_text.
        Коммит: \(commit)
        Время UTC: \(ISO8601DateFormatter().string(from: Date()))

        Проверка: файл создан в отдельном временном vault, а вызов записан в журнал.
        """ + "\n"

        let approval = RejectApproval()
        let audit = ToolLog(file: output.appendingPathComponent("tool-log.json"))
        let runner = ToolRunner(registry: .builtins, approver: approval, audit: audit)
        let context = ToolContext(writeScope: WriteScope(filePaths: [note.path]))
            .authorizingUserRequest("Создай файл \(note.path) с заметкой о проверке CI")
        _ = try await runner.invoke(name: "write_text",
                                    arguments: ["path": .string(note.path), "text": .string(content)],
                                    source: .llm, context: context)

        guard try String(contentsOf: note, encoding: .utf8) == content,
              await approval.requests == 0 else {
            throw NSError(domain: "CIProjectNote", code: 4,
                          userInfo: [NSLocalizedDescriptionKey: "file differs or requested unexpected approval"])
        }
        let entries = try await audit.entries()
        guard entries.count == 1, entries[0].name == "write_text",
              entries[0].source == "llm", entries[0].outcome.hasPrefix("success:") else {
            throw NSError(domain: "CIProjectNote", code: 5,
                          userInfo: [NSLocalizedDescriptionKey: "tool audit is incomplete"])
        }
        let result = ["commit": commit, "note": "vault/CI-Note.md",
                      "audit": "tool-log.json", "status": "success"]
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output.appendingPathComponent("result.json"), options: .atomic)
        print("PASS: production ToolRunner created and audited \(note.lastPathComponent)")
    }
}
