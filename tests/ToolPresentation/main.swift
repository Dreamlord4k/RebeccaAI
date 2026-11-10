import Foundation
import RebeccAICore

@main
struct ToolPresentationChecks {
    static func main() {
        let write = ToolPresentation.result(
            name: "write_text",
            arguments: ["path": .string("/tmp/заметка.md"), "text": .string("привет")],
            value: .object(["path": .string("/tmp/заметка.md"), "bytes": .integer(6), "verified": .boolean(true)])
        )
        precondition(write.summary == "Файл записан: заметка.md.")
        precondition(write.links == [PresentationResult.Link(kind: .file, title: "заметка.md", address: "/tmp/заметка.md")])

        let append = ToolPresentation.result(
            name: "write_text",
            arguments: ["path": .string("/tmp/note.md"), "text": .string("x"), "append": .boolean(true)],
            value: .object(["path": .string("/tmp/note.md")])
        )
        precondition(append.summary == "Текст добавлен: note.md.")

        let files = ToolPresentation.result(
            name: "find_files",
            arguments: ["query": .string("note")],
            value: .object(["paths": .array([.string("/tmp/a.md"), .string("/tmp/b.md")]),
                            "truncated": .boolean(false)])
        )
        precondition(files.summary == "Найдено файлов: 2.")
        precondition(files.links.count == 2)

        let shellOK = ToolPresentation.result(
            name: "run_shell",
            arguments: ["command": .string("true"), "explanation": .string("test")],
            value: .object(["exitCode": .integer(0), "stdout": .string("secret"), "stderr": .string(""), "truncated": .boolean(false)])
        )
        precondition(shellOK.summary == "Команда выполнена." && shellOK.links.isEmpty)
        precondition(!shellOK.summary.contains("secret") && !shellOK.summary.contains("true"))
        let shellFail = ToolPresentation.result(
            name: "run_shell",
            arguments: ["command": .string("false"), "explanation": .string("test")],
            value: .object(["exitCode": .integer(1), "stdout": .string(""), "stderr": .string(""), "truncated": .boolean(false)])
        )
        precondition(shellFail.summary == "Команда завершилась с кодом 1." && shellFail.outcome == .failed)

        let app = ToolPresentation.result(
            name: "open_app_named",
            arguments: ["name": .string("Test")],
            value: .object(["status": .string("active"), "name": .string("Test")])
        )
        precondition(app.summary == "Приложение Test запущено и активно.")

        let denied = ToolPresentation.failure(name: "run_shell", arguments: [:], error: ToolRunnerError.denied)
        precondition(denied.summary == "Действие отменено." && denied.outcome == .declined)
        let partial = ToolPresentation.failure(
            name: "write_text", arguments: [:],
            error: PartialExecutionError(completed: ["write_text — /tmp/secret"], reason: "timeout")
        )
        precondition(partial.outcome == .partial && !partial.summary.contains("write_text"))
        let unknown = ToolPresentation.result(name: "mystery", arguments: [:],
                                              value: .object(["secret": .string("/tmp/x")]))
        precondition(unknown.summary == "Действие выполнено." && unknown.links.isEmpty)

        print("PASS: tool presentation hides raw JSON/paths/tool names and keeps outcomes distinct")
    }
}
