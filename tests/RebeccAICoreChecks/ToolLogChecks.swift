import Foundation
import RebeccAICore

func toolLogChecks() async -> [(String, Bool)] {
    guard let root = ProcessInfo.processInfo.environment["REBECCAI_CHECK_DIR"] else { return [("log test directory configured", false)] }
    let dir = URL(fileURLWithPath: root).appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    do {
        let file = dir.appendingPathComponent("log.json")
        let log = ToolLog(file: file)
        let id = UUID()
        try await log.begin(id: id, name: "write_test", source: .ui,
                            arguments: ["text": .string(String(repeating: "a", count: 4000))])
        try await log.finish(id: id, result: .failure(ToolRunnerError.denied))
        let entries = try await ToolLog(file: file).entries()
        let truncated = entries.count == 1 && entries[0].arguments.contains("[truncated]")
            && entries[0].outcome.contains("denied")
        let diagnosticID = UUID()
        try await log.begin(id: diagnosticID, name: "chat_diagnostic", source: .llm, arguments: [:])
        try await log.finish(id: diagnosticID, result: .failure(OllamaError.timeout))
        let diagnostic = try await log.entries().last
        let loggedDiagnostic = diagnostic?.name == "chat_diagnostic" && diagnostic?.outcome.contains("timeout") == true && diagnostic?.arguments == "{}"
        let historyID = UUID()
        try await log.begin(id: historyID, name: "open_url", source: .historySelection, arguments: ["url": .string("https://example.com/private-token")])
        try await log.finish(id: historyID, result: .success(.boolean(true)))
        let historyEntry = try await log.entries().last
        let privateHistory = historyEntry?.arguments.contains("private-token") == false && historyEntry?.source == "historySelection"
        let choiceID = UUID()
        try await log.begin(id: choiceID, name: "open_site", source: .llm, arguments: ["name": .string("unknown")])
        try await log.finish(id: choiceID, result: .failure(WebsiteChoiceRequired(name: "unknown")))
        let choiceEntry = try await log.entries().first(where: { $0.id == choiceID })
        let selectionLogged = choiceEntry?.outcome.hasPrefix("needs_selection:") == true &&
            choiceEntry?.outcome.contains("Нужно выбрать адрес сайта") == true
        let exportFile = dir.appendingPathComponent("export.json")
        try await log.export(to: exportFile)
        let exported = (try? JSONDecoder().decode([ToolLogEntry].self, from: Data(contentsOf: exportFile)))?.count == (try await log.entries().count)
        try await log.clear()
        let cleared = try await log.entries().isEmpty
        let broken = Data("broken".utf8)
        try broken.write(to: file, options: .atomic)
        var blocked = false
        do { try await log.begin(id: UUID(), name: "test", source: .ui, arguments: [:]) }
        catch ToolLogError.invalidLog { blocked = true }
        let untouched = try Data(contentsOf: file) == broken
        let rotating = ToolLog(file: dir.appendingPathComponent("rotation.json"))
        for index in 0..<205 {
            let entry = UUID()
            try await rotating.begin(id: entry, name: "test_\(index)", source: .ui, arguments: [:])
            try await rotating.finish(id: entry, result: .success(.boolean(true)))
        }
        let rotated = try await rotating.entries()
        let rotation = rotated.count == 200 && rotated.first?.name == "test_5" && rotated.last?.name == "test_204"
        return [("bounded log survives restart and records denial", truncated),
                ("chat timeout is logged without prompt text", loggedDiagnostic),
                ("history selections hide private addresses in the audit log", privateHistory),
                ("target choice is logged as needs_selection", selectionLogged),
                ("journal exports and clears only on request", exported && cleared),
                ("log rotates oldest completed entries", rotation),
                ("corrupt log blocks writes without overwrite", blocked && untouched)]
    } catch {
        fputs("Tool log check error: \(error)\n", stderr)
        return [("tool log checks completed", false)]
    }
}
